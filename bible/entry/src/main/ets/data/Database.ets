import { common } from '@kit.AbilityKit';
import { relationalStore } from '@kit.ArkData';
import { BusinessError } from '@kit.BasicServicesKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Constants } from '../common/Constants';

const DOMAIN = 0x0000;
const TAG = 'BibleDatabase';

export class DatabaseInitError extends Error {
  constructor(message: string) {
    super(message);
    this.name = 'DatabaseInitError';
  }
}

let store: relationalStore.RdbStore | undefined = undefined;
let initPromise: Promise<relationalStore.RdbStore> | undefined = undefined;

function rdbDir(context: common.Context): string {
  return `${context.databaseDir}/rdb`;
}

function dbPath(context: common.Context): string {
  return `${rdbDir(context)}/${Constants.DB_NAME}`;
}

function removeDbFiles(context: common.Context): void {
  const paths: string[] = [dbPath(context), `${dbPath(context)}-wal`, `${dbPath(context)}-shm`,
    `${dbPath(context)}.tmp`];
  for (const path of paths) {
    try {
      if (fs.accessSync(path)) {
        fs.unlinkSync(path);
      }
    } catch (e) {
      const err = e as BusinessError;
      hilog.warn(DOMAIN, TAG, 'remove %{public}s failed: %{public}d %{public}s', path, err.code, err.message);
    }
  }
}

function copyRawDatabase(context: common.Context): void {
  const dir = rdbDir(context);
  if (!fs.accessSync(dir)) {
    try {
      fs.mkdirSync(dir, true);
    } catch (e) {
      throw new DatabaseInitError('无法创建数据库目录');
    }
  }
  const content = context.resourceManager.getRawFileContentSync(Constants.DB_NAME);
  const buffer = content.buffer.slice(content.byteOffset, content.byteOffset + content.byteLength) as ArrayBuffer;
  const tmpPath = `${dbPath(context)}.tmp`;
  const file = fs.openSync(tmpPath, fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
  try {
    fs.writeSync(file.fd, buffer);
    fs.fsyncSync(file.fd);
  } finally {
    fs.closeSync(file);
  }
  // 先写临时文件再改名，避免中断后留下半成品数据库
  fs.renameSync(tmpPath, dbPath(context));
}

async function openStore(context: common.Context): Promise<relationalStore.RdbStore> {
  const config: relationalStore.StoreConfig = {
    name: Constants.DB_NAME,
    securityLevel: relationalStore.SecurityLevel.S1
  };
  return await relationalStore.getRdbStore(context, config);
}

async function verifyStore(candidate: relationalStore.RdbStore): Promise<boolean> {
  let resultSet: relationalStore.ResultSet | undefined = undefined;
  try {
    resultSet = await candidate.querySql('SELECT value FROM meta WHERE key = ?', ['schema_version']);
    if (!resultSet.goToFirstRow()) {
      return false;
    }
    const versionOk = resultSet.getString(0) === Constants.DB_SCHEMA_VERSION;
    resultSet.close();
    resultSet = undefined;
    if (!versionOk) {
      return false;
    }
    resultSet = await candidate.querySql('SELECT count(*) AS n FROM verses');
    if (!resultSet.goToFirstRow() || resultSet.getLong(0) !== Constants.EXPECTED_VERSE_COUNT) {
      return false;
    }
    return true;
  } catch (e) {
    const err = e as BusinessError;
    hilog.warn(DOMAIN, TAG, 'verify failed: %{public}d %{public}s', err.code, err.message);
    return false;
  } finally {
    if (resultSet !== undefined) {
      resultSet.close();
    }
  }
}

interface PreservedGroup {
  id: number;
  name: string;
  createdAt: number;
}

interface PreservedBookmark {
  bookId: number;
  chapter: number;
  verse: number;
  createdAt: number;
  groupId: number;
}

interface PreservedRows {
  groups: PreservedGroup[];
  bookmarks: PreservedBookmark[];
  progress: number[][];
}

/** 升级重建前导出用户书签分组/书签/阅读记录，避免 schema 变更丢失。 */
async function readPreserved(source: relationalStore.RdbStore): Promise<PreservedRows> {
  const data: PreservedRows = { groups: [], bookmarks: [], progress: [] };
  try {
    const resultSet = await source.querySql('SELECT id, name, created_at FROM bookmark_groups ORDER BY id');
    try {
      while (resultSet.goToNextRow()) {
        data.groups.push({
          id: resultSet.getLong(0),
          name: resultSet.getString(1),
          createdAt: resultSet.getLong(2)
        });
      }
    } finally {
      resultSet.close();
    }
  } catch (e) {
    const err = e as BusinessError;
    hilog.warn(DOMAIN, TAG, 'read bookmark groups failed: %{public}s', err.message);
  }
  try {
    const resultSet = await source.querySql(
      'SELECT book_id, chapter, verse, created_at, group_id FROM bookmarks');
    try {
      while (resultSet.goToNextRow()) {
        data.bookmarks.push({
          bookId: resultSet.getLong(0),
          chapter: resultSet.getLong(1),
          verse: resultSet.getLong(2),
          createdAt: resultSet.getLong(3),
          groupId: resultSet.getLong(4)
        });
      }
    } finally {
      resultSet.close();
    }
  } catch (e) {
    // v2 及更早的旧库没有 group_id 列
    const err = e as BusinessError;
    hilog.warn(DOMAIN, TAG, 'read bookmarks with group failed, fallback: %{public}s', err.message);
    try {
      const resultSet = await source.querySql('SELECT book_id, chapter, verse, created_at FROM bookmarks');
      try {
        while (resultSet.goToNextRow()) {
          data.bookmarks.push({
            bookId: resultSet.getLong(0),
            chapter: resultSet.getLong(1),
            verse: resultSet.getLong(2),
            createdAt: resultSet.getLong(3),
            groupId: 0
          });
        }
      } finally {
        resultSet.close();
      }
    } catch (fallbackErr) {
      const err2 = fallbackErr as BusinessError;
      hilog.warn(DOMAIN, TAG, 'read bookmarks failed: %{public}s', err2.message);
    }
  }
  try {
    const resultSet = await source.querySql('SELECT book_id, last_chapter, updated_at FROM progress');
    try {
      while (resultSet.goToNextRow()) {
        data.progress.push([resultSet.getLong(0), resultSet.getLong(1), resultSet.getLong(2)]);
      }
    } finally {
      resultSet.close();
    }
  } catch (e) {
    const err = e as BusinessError;
    hilog.warn(DOMAIN, TAG, 'read progress failed: %{public}s', err.message);
  }
  return data;
}

async function restorePreserved(target: relationalStore.RdbStore, data: PreservedRows): Promise<void> {
  for (const group of data.groups) {
    await target.executeSql(
      'INSERT OR IGNORE INTO bookmark_groups (id, name, created_at) VALUES (?, ?, ?)',
      [group.id, group.name, group.createdAt]);
  }
  for (const row of data.bookmarks) {
    await target.executeSql(
      'INSERT OR IGNORE INTO bookmarks (book_id, chapter, verse, created_at, group_id) VALUES (?, ?, ?, ?, ?)',
      [row.bookId, row.chapter, row.verse, row.createdAt, row.groupId]);
  }
  for (const row of data.progress) {
    await target.executeSql('INSERT OR REPLACE INTO progress (book_id, last_chapter, updated_at) VALUES (?, ?, ?)', row);
  }
  if (data.groups.length > 0 || data.bookmarks.length > 0 || data.progress.length > 0) {
    hilog.info(DOMAIN, TAG, 'restored %{public}d groups, %{public}d bookmarks, %{public}d progress rows',
      data.groups.length, data.bookmarks.length, data.progress.length);
  }
}

async function doEnsure(context: common.Context): Promise<relationalStore.RdbStore> {
  try {
    let preserved: PreservedRows | undefined = undefined;
    if (fs.accessSync(dbPath(context))) {
      try {
        const candidate = await openStore(context);
        if (await verifyStore(candidate)) {
          store = candidate;
          hilog.info(DOMAIN, TAG, 'database ready (existing)');
          return candidate;
        }
        preserved = await readPreserved(candidate);
        await candidate.close();
        hilog.warn(DOMAIN, TAG, 'existing database invalid, rebuilding');
      } catch (e) {
        const err = e as BusinessError;
        hilog.warn(DOMAIN, TAG, 'open existing failed: %{public}d %{public}s', err.code, err.message);
      }
      removeDbFiles(context);
    }

    copyRawDatabase(context);
    const candidate = await openStore(context);
    if (!(await verifyStore(candidate))) {
      await candidate.close();
      removeDbFiles(context);
      throw new DatabaseInitError('经文数据库校验失败');
    }
    if (preserved !== undefined) {
      await restorePreserved(candidate, preserved);
    }
    store = candidate;
    hilog.info(DOMAIN, TAG, 'database ready (copied from rawfile)');
    return candidate;
  } catch (e) {
    if (e instanceof DatabaseInitError) {
      throw e;
    }
    let detail = '未知错误';
    if (e instanceof Error) {
      detail = e.message;
    }
    throw new DatabaseInitError(`数据初始化失败：${detail}`);
  }
}

export function ensureDatabase(context: common.Context): Promise<relationalStore.RdbStore> {
  if (store !== undefined) {
    return Promise.resolve(store);
  }
  if (initPromise === undefined) {
    initPromise = doEnsure(context);
    initPromise.catch((e: Error) => {
      initPromise = undefined;
      hilog.error(DOMAIN, TAG, 'ensureDatabase failed: %{public}s', e.message);
    });
  }
  return initPromise;
}
