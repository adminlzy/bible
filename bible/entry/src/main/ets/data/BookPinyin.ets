/**
 * 书卷拼音排序键（无声调全拼），按书目 id 升序（1..66）索引。
 * 用于目录「拼音排序」：先按全拼分组到首字母，再按全拼排序。
 */
export const BOOK_PINYIN: string[] = [
  'chuangshiji', 'chuaijiji', 'liweiji', 'minshuji', 'shenmingji', 'yueshuyaji',
  'shishiji', 'ludeji', 'samuerjishang', 'samuerjixia', 'liewangjishang', 'liewangjixia',
  'lidaizhishang', 'lidaizhixia', 'yisilaji', 'niximiji', 'yisitieji', 'yueboji',
  'shipian', 'zhenyan', 'chuandaoshu', 'yage', 'yisaiyashu', 'yelimishu',
  'yelimiaige', 'yixijieshu', 'danyilishu', 'hexiashu', 'yueershu', 'amosishu',
  'ebadiyashu', 'yuenashu', 'mijiashu', 'nahongshu', 'habagushu', 'xifanyashu',
  'hagaishu', 'sajialiyashu', 'malajishu', 'mataifuyin', 'makefuyin', 'lujiafuyin',
  'yuehanfuyin', 'shituxingchuan', 'luomashu', 'gelinduoqianshu', 'gelinduohoushu', 'jialataishu',
  'yifusuoshu', 'feilibishu', 'geluoxishu', 'tiesaluonijiaqianshu', 'tiesaluonijiahoushu',
  'timotaiqianshu', 'timotaihoushu', 'tiduoshu', 'feilimenshu', 'xibolaishu', 'yageshu',
  'bideqianshu', 'bidehoushu', 'yuehanyishu', 'yuehanershu', 'yuehansanshu', 'youdashu',
  'qishilu'
];

export function bookPinyin(bookId: number): string {
  const index = bookId - 1;
  if (index < 0 || index >= BOOK_PINYIN.length) {
    return '';
  }
  return BOOK_PINYIN[index];
}
