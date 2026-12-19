import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { Constants } from '../common/Constants';
import { LoadStatus } from '../common/LoadStatus';
import { Palette, Theme } from '../common/Theme';
import { BookmarkCard } from '../components/BookmarkCard';
import { BookmarkRepository } from '../data/BookmarkRepository';
import { ensureDatabase } from '../data/Database';
import { SettingsStore } from '../data/SettingsStore';
import { BookmarkGroup, BookmarkItem } from '../model/Bookmark';
import { ReaderParams } from '../model/RouteParams';

const DOMAIN = 0x0000;
// FR-7：列表内容最大宽度，平板/横屏下居中，页面背景仍全宽
const CONTENT_MAX_WIDTH = 720;
const FILTER_ALL = 0;
const FILTER_UNGROUPED = -1;
const GROUP_NAME_MAX_LENGTH = 12;
const PICKER_SHEET_HEIGHT = 460;
const NAME_SHEET_HEIGHT = 190;

interface BookmarkSection {
  key: string;
  title: string;
  items: BookmarkItem[];
}

interface ChipItem {
  key: string;
  label: string;
  count: number;
  filter: number;
  chipId: string;
}

@Component
export struct BookmarksPage {
  pathStack: NavPathStack = new NavPathStack();

  @State status: LoadStatus = LoadStatus.Loading;
  @State errorMsg: string = '';
  @State items: BookmarkItem[] = [];
  @State groups: BookmarkGroup[] = [];
  /** 当前筛选：FILTER_ALL / FILTER_UNGROUPED / 分组 id(>0)。 */
  @State activeFilter: number = FILTER_ALL;
  @State dataVersion: number = 0;
  @State groupPickerVisible: boolean = false;
  @State pendingBookmarkId: number = 0;
  @State pendingGroupId: number = 0;
  @State nameSheetVisible: boolean = false;
  @State nameInput: string = '';
  /** 0 为新建，>0 为重命名目标分组 id。 */
  @State editingGroupId: number = 0;
  /** 从「移动到分组」新建分组时，创建后自动归入的书签 id。 */
  @State assignAfterCreateId: number = 0;
  @StorageLink('settings.theme') theme: string = 'system';
  @StorageProp('theme.isDark') isDark: boolean = false;
  /** 书签按添加时间排序：desc 最新在前，asc 最早在前。 */
  @StorageLink('bookmarks.sort') bookmarkSort: string = 'desc';

  private repo: BookmarkRepository | undefined = undefined;

  aboutToAppear(): void {
    this.load();
  }

  async load(): Promise<void> {
    this.status = LoadStatus.Loading;
    this.errorMsg = '';
    try {
      const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
      this.repo = new BookmarkRepository(await ensureDatabase(context));
      await this.loadData();
      this.status = LoadStatus.Ready;
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'BookmarksPage', 'load failed: %{public}s', err.message);
      this.errorMsg = err.message;
      this.status = LoadStatus.Error;
    }
  }

  /** 重新拉取分组与书签，保持当前列表不闪加载态。 */
  private async loadData(): Promise<void> {
    const repo = this.repo;
    if (repo === undefined) {
      return;
    }
    const groups = await repo.listGroups();
    const items = await repo.list();
    this.groups = groups;
    this.items = items;
    this.dataVersion += 1;
    if (this.activeFilter > 0 && !groups.some((group: BookmarkGroup) => group.id === this.activeFilter)) {
      this.activeFilter = FILTER_ALL;
    }
  }

  private async reloadSilently(): Promise<void> {
    try {
      await this.loadData();
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'BookmarksPage', 'reload failed: %{public}s', err.message);
    }
  }

  openBookmark(item: BookmarkItem): void {
    const params: ReaderParams = { bookId: item.bookId, chapter: item.chapter, verse: item.verse };
    this.pathStack.pushPathByName(Constants.ROUTE_READER, params);
  }

  deleteBookmark(item: BookmarkItem): void {
    if (this.repo === undefined) {
      return;
    }
    this.repo.removeById(item.id).then(() => {
      AppStorage.setOrCreate('bookmarks.changed', Date.now());
      this.load();
    }).catch((e: Object) => {
      const err = e as Error;
      hilog.error(DOMAIN, 'BookmarksPage', 'delete failed: %{public}s', err.message);
    });
  }

  private openGroupPicker(item: BookmarkItem): void {
    this.pendingBookmarkId = item.id;
    this.pendingGroupId = item.groupId;
    this.groupPickerVisible = true;
  }

  private async selectPendingGroup(groupId: number): Promise<void> {
    const repo = this.repo;
    if (repo === undefined) {
      return;
    }
    const bookmarkId = this.pendingBookmarkId;
    this.groupPickerVisible = false;
    try {
      await repo.setBookmarkGroup(bookmarkId, groupId);
      AppStorage.setOrCreate('bookmarks.changed', Date.now());
      await this.loadData();
      let message = '已移入未分组';
      for (const group of this.groups) {
        if (group.id === groupId) {
          message = `已移入「${group.name}」`;
          break;
        }
      }
      this.toast(message);
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'BookmarksPage', 'move bookmark failed: %{public}s', err.message);
      this.toast('分组操作失败');
    }
  }

  private openCreateGroup(assignBookmarkId: number): void {
    this.editingGroupId = 0;
    this.assignAfterCreateId = assignBookmarkId;
    this.nameInput = '';
    this.nameSheetVisible = true;
  }

  private startCreateFromPicker(): void {
    this.editingGroupId = 0;
    this.assignAfterCreateId = this.pendingBookmarkId;
    this.nameInput = '';
    this.groupPickerVisible = false;
    setTimeout(() => {
      this.nameSheetVisible = true;
    }, 320);
  }

  private openRenameGroup(group: BookmarkGroup): void {
    this.editingGroupId = group.id;
    this.assignAfterCreateId = 0;
    this.nameInput = group.name;
    this.nameSheetVisible = true;
  }

  private async confirmName(): Promise<void> {
    const repo = this.repo;
    if (repo === undefined) {
      return;
    }
    const name = this.nameInput.trim();
    if (name === '') {
      this.toast('请输入分组名称');
      return;
    }
    for (const group of this.groups) {
      if (group.id !== this.editingGroupId && group.name === name) {
        this.toast('分组名称已存在');
        return;
      }
    }
    const editingId = this.editingGroupId;
    const assignId = this.assignAfterCreateId;
    try {
      if (editingId > 0) {
        await repo.renameGroup(editingId, name);
        AppStorage.setOrCreate('bookmarks.changed', Date.now());
        this.toast('已重命名分组');
      } else {
        const groupId = await repo.createGroup(name);
        if (assignId > 0) {
          await repo.setBookmarkGroup(assignId, groupId);
          this.toast(`已归入「${name}」`);
        } else {
          this.toast('已新建分组');
        }
        AppStorage.setOrCreate('bookmarks.changed', Date.now());
      }
      this.nameSheetVisible = false;
      await this.loadData();
    } catch (e) {
      const err = e as Error;
      hilog.error(DOMAIN, 'BookmarksPage', 'save group failed: %{public}s', err.message);
      this.toast('分组操作失败');
    }
  }

  private activeGroup(): BookmarkGroup | undefined {
    if (this.activeFilter <= 0) {
      return undefined;
    }
    for (const group of this.groups) {
      if (group.id === this.activeFilter) {
        return group;
      }
    }
    return undefined;
  }

  private activeGroupName(): string {
    const group = this.activeGroup();
    return group === undefined ? '' : group.name;
  }

  private confirmDeleteGroup(group: BookmarkGroup): void {
    const count = this.countFor(group.id);
    AlertDialog.show({
      title: `删除分组「${group.name}」？`,
      message: count > 0 ? `组内 ${count} 条书签将移入「未分组」` : '该分组暂无书签',
      autoCancel: true,
      alignment: DialogAlignment.Center,
      primaryButton: {
        value: '取消',
        action: () => {
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: '#D0564C',
        action: () => {
          this.deleteGroup(group);
        }
      }
    });
  }

  private deleteGroup(group: BookmarkGroup): void {
    const repo = this.repo;
    if (repo === undefined) {
      return;
    }
    repo.deleteGroup(group.id).then(() => {
      if (this.activeFilter === group.id) {
        this.activeFilter = FILTER_ALL;
      }
      AppStorage.setOrCreate('bookmarks.changed', Date.now());
      this.reloadSilently();
      this.toast('已删除分组');
    }).catch((e: Object) => {
      const err = e as Error;
      hilog.error(DOMAIN, 'BookmarksPage', 'delete group failed: %{public}s', err.message);
      this.toast('分组操作失败');
    });
  }

  private countFor(filter: number): number {
    if (filter === FILTER_ALL) {
      return this.items.length;
    }
    if (filter === FILTER_UNGROUPED) {
      return this.items.filter((item: BookmarkItem) => item.groupId === 0).length;
    }
    return this.items.filter((item: BookmarkItem) => item.groupId === filter).length;
  }

  private newestFirst(): boolean {
    return this.bookmarkSort !== 'asc';
  }

  private toggleSort(): void {
    this.bookmarkSort = this.newestFirst() ? 'asc' : 'desc';
    const context = this.getUIContext().getHostContext() as common.UIAbilityContext;
    SettingsStore.save(context, SettingsStore.KEY_BOOKMARKS_SORT, this.bookmarkSort).catch((e: Object) => {
      const err = e as Error;
      hilog.warn(DOMAIN, 'BookmarksPage', 'save bookmark sort failed: %{public}s', err.message);
    });
  }

  private sortedItems(items: BookmarkItem[]): BookmarkItem[] {
    const sorted = items.slice();
    const newestFirst = this.newestFirst();
    sorted.sort((a: BookmarkItem, b: BookmarkItem) => {
      if (a.createdAt !== b.createdAt) {
        return newestFirst ? b.createdAt - a.createdAt : a.createdAt - b.createdAt;
      }
      return newestFirst ? b.id - a.id : a.id - b.id;
    });
    return sorted;
  }

  private filteredItems(): BookmarkItem[] {
    if (this.activeFilter === FILTER_ALL) {
      return this.sortedItems(this.items);
    }
    if (this.activeFilter === FILTER_UNGROUPED) {
      return this.sortedItems(this.items.filter((item: BookmarkItem) => item.groupId === 0));
    }
    return this.sortedItems(this.items.filter((item: BookmarkItem) => item.groupId === this.activeFilter));
  }

  private sections(): BookmarkSection[] {
    const sorted = this.sortedItems(this.items);
    const result: BookmarkSection[] = [];
    for (const group of this.groups) {
      const items = sorted.filter((item: BookmarkItem) => item.groupId === group.id);
      if (items.length > 0) {
        result.push({ key: `g${group.id}`, title: group.name, items: items });
      }
    }
    const ungrouped = sorted.filter((item: BookmarkItem) => item.groupId === 0);
    if (ungrouped.length > 0) {
      result.push({ key: 'ungrouped', title: '未分组', items: ungrouped });
    }
    return result;
  }

  private chips(version: number): ChipItem[] {
    const list: ChipItem[] = [];
    const allCount = this.countFor(FILTER_ALL);
    list.push({
      key: `${version}-all-${allCount}-${this.activeFilter === FILTER_ALL ? 1 : 0}`,
      label: '全部',
      count: allCount,
      filter: FILTER_ALL,
      chipId: 'bookmarkFilterAll'
    });
    for (const group of this.groups) {
      const count = this.countFor(group.id);
      list.push({
        key: `${version}-${group.id}-${group.name}-${count}-${this.activeFilter === group.id ? 1 : 0}`,
        label: group.name,
        count: count,
        filter: group.id,
        chipId: `bookmarkGroupChip-${group.id}`
      });
    }
    if (this.groups.length > 0) {
      const count = this.countFor(FILTER_UNGROUPED);
      list.push({
        key: `${version}-ungrouped-${count}-${this.activeFilter === FILTER_UNGROUPED ? 1 : 0}`,
        label: '未分组',
        count: count,
        filter: FILTER_UNGROUPED,
        chipId: 'bookmarkFilterUngrouped'
      });
    }
    return list;
  }

  private filteredEmptyTitle(): string {
    if (this.activeFilter === FILTER_UNGROUPED) {
      return '未分组里还没有书签';
    }
    const group = this.activeGroup();
    return group === undefined ? '还没有书签' : `「${group.name}」里还没有书签`;
  }

  private toast(message: string): void {
    this.getUIContext().getPromptAction().showToast({ message: message });
  }

  private palette(): Palette {
    return Theme.palette(this.theme, this.isDark);
  }

  build() {
    this.Content();
  }

  @Builder
  Content() {
    NavDestination() {
      Column() {
        if (this.status === LoadStatus.Loading) {
          this.LoadingView()
        } else if (this.status === LoadStatus.Error) {
          this.ErrorView()
        } else if (this.items.length === 0 && this.groups.length === 0) {
          this.EmptyView()
        } else {
          Column() {
            this.SummaryRow()
            this.GroupBar(this.dataVersion)
            if (this.activeFilter > 0 && this.activeGroup() !== undefined) {
              this.GroupActionsRow()
            }
            if (this.filteredItems().length === 0) {
              this.FilterEmptyView()
            } else if (this.activeFilter === FILTER_ALL && this.groups.length > 0) {
              this.GroupedList()
            } else {
              this.FlatList()
            }
          }
          .width('100%')
          .layoutWeight(1)
          .bindSheet($$this.groupPickerVisible, this.GroupPickerSheet(), {
            height: PICKER_SHEET_HEIGHT,
            dragBar: true,
            showClose: false,
            backgroundColor: this.palette().surface,
            onDisappear: () => {
              this.groupPickerVisible = false;
            }
          })
        }
      }
      .width('100%')
      .height('100%')
      .backgroundColor(this.palette().background)
      .bindSheet($$this.nameSheetVisible, this.NameSheet(), {
        height: NAME_SHEET_HEIGHT,
        dragBar: true,
        showClose: false,
        keyboardAvoidMode: SheetKeyboardAvoidMode.TRANSLATE_AND_RESIZE,
        backgroundColor: this.palette().surface,
        onDisappear: () => {
          this.nameSheetVisible = false;
        }
      })
    }
    .title('书签')
    .backgroundColor(this.palette().background)
    .onShown(() => {
      if (this.status === LoadStatus.Ready) {
        this.load();
      }
    })
  }

  @Builder
  SummaryRow() {
    Row({ space: 8 }) {
      Text(`共 ${this.items.length} 条书签`)
        .fontSize(12)
        .fontColor(this.palette().tertiaryText)
      Blank()
      Row({ space: 3 }) {
        SymbolGlyph(this.newestFirst() ? $r('sys.symbol.chevron_down') : $r('sys.symbol.chevron_up'))
          .fontSize(9)
          .fontColor([this.palette().accent])
        Text(this.newestFirst() ? '最新添加' : '最早添加')
          .fontSize(12)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accent)
      }
      .height(32)
      .padding({ left: 12, right: 12 })
      .borderRadius(16)
      .backgroundColor(this.palette().accentSoft)
      .stateStyles({
        pressed: {
          .backgroundColor(this.palette().pressed)
        }
      })
      .id('bookmarkSortBtn')
      .accessibilityGroup(true)
      .accessibilityText(this.newestFirst() ? '按添加时间排序，最新添加在前，点击切换为最早添加在前' :
        '按添加时间排序，最早添加在前，点击切换为最新添加在前')
      .onClick(() => {
        this.toggleSort();
      })
      Text('＋ 新建分组')
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().accent)
        .height(32)
        .padding({ left: 12, right: 12 })
        .borderRadius(16)
        .backgroundColor(this.palette().accentSoft)
        .stateStyles({
          pressed: {
            .backgroundColor(this.palette().pressed)
          }
        })
        .id('bookmarkNewGroupBtn')
        .accessibilityText('新建书签分组')
        .onClick(() => {
          this.openCreateGroup(0);
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      left: Theme.PAGE_PADDING,
      right: Theme.PAGE_PADDING,
      top: 10,
      bottom: 4
    })
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
  }

  @Builder
  GroupActionsRow() {
    Row({ space: 10 }) {
      Text(`当前分组：${this.activeGroupName()}`)
        .fontSize(12)
        .fontColor(this.palette().secondaryText)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
        .layoutWeight(1)
      Text('重命名分组')
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().accent)
        .height(32)
        .padding({ left: 12, right: 12 })
        .borderRadius(16)
        .backgroundColor(this.palette().accentSoft)
        .stateStyles({
          pressed: {
            .backgroundColor(this.palette().pressed)
          }
        })
        .id('bookmarkRenameGroupBtn')
        .accessibilityText('重命名当前分组')
        .onClick(() => {
          const group = this.activeGroup();
          if (group !== undefined) {
            this.openRenameGroup(group);
          }
        })
      Text('删除分组')
        .fontSize(12)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().danger)
        .height(32)
        .padding({ left: 12, right: 12 })
        .borderRadius(16)
        .backgroundColor(this.palette().dangerSoft)
        .stateStyles({
          pressed: {
            .backgroundColor(this.palette().pressed)
          }
        })
        .id('bookmarkDeleteGroupBtn')
        .accessibilityText('删除当前分组')
        .onClick(() => {
          const group = this.activeGroup();
          if (group !== undefined) {
            this.confirmDeleteGroup(group);
          }
        })
    }
    .width('100%')
    .alignItems(VerticalAlign.Center)
    .padding({
      left: Theme.PAGE_PADDING,
      right: Theme.PAGE_PADDING,
      top: 2,
      bottom: 4
    })
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
  }

  @Builder
  GroupBar(version: number) {
    Scroll() {
      Row({ space: 8 }) {
        ForEach(this.chips(version), (chip: ChipItem) => {
          this.FilterChip(chip.label, chip.count, chip.filter, chip.chipId)
        }, (chip: ChipItem) => chip.key)
      }
      .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 8, bottom: 6 })
    }
    .scrollable(ScrollDirection.Horizontal)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Fade)
    .align(Alignment.Start)
    .width('100%')
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
  }

  @Builder
  FilterChip(label: string, count: number, filter: number, chipId: string) {
    Row({ space: 5 }) {
      Text(label)
        .fontSize(12)
        .fontWeight(this.activeFilter === filter ? FontWeight.Medium : FontWeight.Regular)
        .fontColor(this.activeFilter === filter ? this.palette().onAccent : this.palette().secondaryText)
        .maxLines(1)
      Text(`${count}`)
        .fontSize(11)
        .fontColor(this.activeFilter === filter ? this.palette().onAccent : this.palette().tertiaryText)
    }
    .height(34)
    .padding({ left: 14, right: 14 })
    .borderRadius(17)
    .backgroundColor(this.activeFilter === filter ? this.palette().accent : this.palette().surface)
    .border({
      width: this.activeFilter === filter ? 0 : 0.5,
      color: this.palette().cardBorder
    })
    .id(chipId)
    .accessibilityGroup(true)
    .accessibilityText(`${label}，${count} 条书签${this.activeFilter === filter ? '，当前筛选' : ''}`)
    .onClick(() => {
      this.activeFilter = filter;
    })
  }

  @Builder
  GroupedList() {
    List() {
      ForEach(this.sections(), (section: BookmarkSection) => {
        ListItemGroup({ header: this.SectionHeader(`${section.title} · ${section.items.length} 条`) }) {
          ForEach(section.items, (item: BookmarkItem) => {
            ListItem() {
              this.Card(item)
            }
            .margin({ bottom: 10 })
          }, (item: BookmarkItem) =>
            `${this.dataVersion}-${this.bookmarkSort}-${item.id}-${item.groupId}-${item.groupName}`)
        }
      }, (section: BookmarkSection) =>
        `${this.dataVersion}-${this.bookmarkSort}-${section.key}-${section.items.length}`)
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 4, bottom: 16 })
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
    .sticky(StickyStyle.Header)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Fade)
  }

  @Builder
  SectionHeader(text: string) {
    Text(text)
      .fontSize(12)
      .fontWeight(FontWeight.Medium)
      .fontColor(this.palette().tertiaryText)
      .letterSpacing(1)
      .width('100%')
      .padding({ top: 10, bottom: 6 })
      .backgroundColor(this.palette().background)
  }

  @Builder
  FlatList() {
    List({ space: 10 }) {
      ForEach(this.filteredItems(), (item: BookmarkItem) => {
        ListItem() {
          this.Card(item)
        }
      }, (item: BookmarkItem) =>
        `${this.dataVersion}-${this.bookmarkSort}-${item.id}-${item.groupId}-${item.groupName}`)
    }
    .width('100%')
    .layoutWeight(1)
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 10, bottom: 16 })
    .constraintSize({ maxWidth: CONTENT_MAX_WIDTH })
    .alignSelf(ItemAlign.Center)
    .scrollBar(BarState.Off)
    .edgeEffect(EdgeEffect.Fade)
  }

  @Builder
  Card(item: BookmarkItem) {
    BookmarkCard({
      item: item,
      showDelete: true,
      showGroup: true,
      onOpen: (target: BookmarkItem) => {
        this.openBookmark(target);
      },
      onDelete: (target: BookmarkItem) => {
        this.deleteBookmark(target);
      },
      onChangeGroup: (target: BookmarkItem) => {
        this.openGroupPicker(target);
      }
    })
  }

  @Builder
  GroupPickerSheet() {
    Column() {
      Text('移动到分组')
        .fontSize(17)
        .fontWeight(FontWeight.Bold)
        .fontColor(this.palette().text)
        .width('100%')
        .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 12, bottom: 12 })
      List({ space: 6 }) {
        ListItem() {
          this.GroupOptionRow('未分组', 0)
        }
        ForEach(this.groups, (group: BookmarkGroup) => {
          ListItem() {
            this.GroupOptionRow(group.name, group.id)
          }
        }, (group: BookmarkGroup) => group.id.toString())
        ListItem() {
          Row({ space: 6 }) {
            Text('＋')
              .fontSize(15)
              .fontColor(this.palette().accent)
            Text('新建分组')
              .fontSize(15)
              .fontWeight(FontWeight.Medium)
              .fontColor(this.palette().accent)
          }
          .width('100%')
          .height(52)
          .padding({ left: 14, right: 14 })
          .borderRadius(14)
          .backgroundColor(this.palette().accentSoft)
          .stateStyles({
            pressed: {
              .backgroundColor(this.palette().pressed)
            }
          })
          .id('bookmarkGroupNewFromPicker')
          .accessibilityText('新建分组并移动到此分组')
          .onClick(() => {
            this.startCreateFromPicker();
          })
        }
      }
      .width('100%')
      .layoutWeight(1)
      .padding({ left: 12, right: 12, bottom: 16 })
      .scrollBar(BarState.Off)
      .edgeEffect(EdgeEffect.Fade)
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  GroupOptionRow(name: string, groupId: number) {
    Row() {
      Text(name)
        .fontSize(15)
        .fontWeight(groupId === this.pendingGroupId ? FontWeight.Medium : FontWeight.Normal)
        .fontColor(groupId === this.pendingGroupId ? this.palette().accent : this.palette().text)
        .layoutWeight(1)
        .maxLines(1)
        .textOverflow({ overflow: TextOverflow.Ellipsis })
      if (groupId === this.pendingGroupId) {
        Text('✓')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accent)
      }
    }
    .width('100%')
    .height(52)
    .padding({ left: 14, right: 14 })
    .borderRadius(14)
    .backgroundColor(groupId === this.pendingGroupId ? this.palette().accentSoft : Theme.TRANSPARENT)
    .stateStyles({
      pressed: {
        .backgroundColor(this.palette().pressed)
      }
    })
    .id(`bookmarkGroupOption-${groupId}`)
    .accessibilityText(`${name}${groupId === this.pendingGroupId ? '，当前分组' : ''}`)
    .onClick(() => {
      this.selectPendingGroup(groupId);
    })
  }

  @Builder
  NameSheet() {
    Column({ space: 12 }) {
      Row({ space: 8 }) {
        Text('取消')
          .fontSize(15)
          .fontColor(this.palette().secondaryText)
          .textAlign(TextAlign.Start)
          .height(36)
          .padding({ left: 8, right: 8 })
          .borderRadius(10)
          .stateStyles({
            pressed: {
              .backgroundColor(this.palette().pressed)
            }
          })
          .id('bookmarkGroupNameCancel')
          .onClick(() => {
            this.nameSheetVisible = false;
          })
        Text(this.editingGroupId > 0 ? '重命名分组' : '新建分组')
          .fontSize(17)
          .fontWeight(FontWeight.Bold)
          .fontColor(this.palette().text)
          .textAlign(TextAlign.Center)
          .layoutWeight(1)
        Text(this.editingGroupId > 0 ? '保存' : '创建')
          .fontSize(15)
          .fontWeight(FontWeight.Medium)
          .fontColor(this.palette().accent)
          .textAlign(TextAlign.End)
          .height(36)
          .padding({ left: 8, right: 8 })
          .borderRadius(10)
          .stateStyles({
            pressed: {
              .backgroundColor(this.palette().pressed)
            }
          })
          .id('bookmarkGroupNameConfirm')
          .accessibilityText(this.editingGroupId > 0 ? '保存分组名称' : '创建分组')
          .onClick(() => {
            this.confirmName();
          })
      }
      .width('100%')
      .alignItems(VerticalAlign.Center)
      TextInput({ text: this.nameInput, placeholder: `输入分组名称（最多 ${GROUP_NAME_MAX_LENGTH} 字）` })
        .fontSize(15)
        .fontColor(this.palette().text)
        .placeholderColor(this.palette().tertiaryText)
        .backgroundColor(this.palette().field)
        .borderRadius(14)
        .height(48)
        .width('100%')
        .padding({ left: 14, right: 14 })
        .maxLength(GROUP_NAME_MAX_LENGTH)
        .cancelButton({ style: CancelButtonStyle.INPUT })
        .id('bookmarkGroupNameInput')
        .onChange((value: string) => {
          this.nameInput = value;
        })
        .onSubmit((enterKey: EnterKeyType, event: SubmitEvent) => {
          this.confirmName();
        })
    }
    .width('100%')
    .padding({ left: Theme.PAGE_PADDING, right: Theme.PAGE_PADDING, top: 14, bottom: 14 })
  }

  @Builder
  FilterEmptyView() {
    Column({ space: 8 }) {
      Text(this.filteredEmptyTitle())
        .fontSize(14)
        .fontColor(this.palette().secondaryText)
      Text('点击书签上的分组标签即可归类')
        .fontSize(12)
        .fontColor(this.palette().tertiaryText)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  EmptyView() {
    Column({ space: 10 }) {
      Row() {
        SymbolGlyph($r('sys.symbol.bookmark'))
          .fontSize(30)
          .fontColor([this.palette().accent])
      }
      .width(72)
      .height(72)
      .borderRadius(36)
      .justifyContent(FlexAlign.Center)
      .backgroundColor(this.palette().accentSoft)
      .margin({ bottom: 4 })
      Text('还没有书签')
        .fontSize(16)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().text)
      Text('长按经文即可添加书签')
        .fontSize(13)
        .fontColor(this.palette().tertiaryText)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
    .alignItems(HorizontalAlign.Center)
  }

  @Builder
  LoadingView() {
    Column({ space: 16 }) {
      LoadingProgress()
        .width(48)
        .height(48)
      Text('正在加载书签…')
        .fontSize(16)
        .fontColor(this.palette().secondaryText)
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  ErrorView() {
    Column({ space: 16 }) {
      Text('书签加载失败')
        .fontSize(18)
        .fontWeight(FontWeight.Medium)
        .fontColor(this.palette().text)
      Text(this.errorMsg)
        .fontSize(14)
        .fontColor(this.palette().tertiaryText)
        .textAlign(TextAlign.Center)
        .padding({ left: 32, right: 32 })
      Button('重试')
        .onClick(() => {
          this.load();
        })
    }
    .width('100%')
    .layoutWeight(1)
    .justifyContent(FlexAlign.Center)
  }
}
