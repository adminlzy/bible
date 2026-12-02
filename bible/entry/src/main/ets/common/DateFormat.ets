/** 书签添加时间的相对展示：刚刚 / N 分钟前 / 今天 / 昨天 / M月D日 / YYYY年M月D日。 */
export function formatRelativeDate(createdAt: number): string {
  if (createdAt <= 0) {
    return '';
  }
  const now = Date.now();
  const diff = now - createdAt;
  if (diff < 60 * 1000) {
    return '刚刚';
  }
  if (diff < 60 * 60 * 1000) {
    return `${Math.floor(diff / 60000)} 分钟前`;
  }
  const created = new Date(createdAt);
  const today = new Date(now);
  const createdDayStart = new Date(created.getFullYear(), created.getMonth(), created.getDate()).getTime();
  const todayDayStart = new Date(today.getFullYear(), today.getMonth(), today.getDate()).getTime();
  const dayDiff = Math.floor((todayDayStart - createdDayStart) / (24 * 60 * 60 * 1000));
  if (dayDiff === 0) {
    return '今天';
  }
  if (dayDiff === 1) {
    return '昨天';
  }
  if (created.getFullYear() === today.getFullYear()) {
    return `${created.getMonth() + 1}月${created.getDate()}日`;
  }
  return `${created.getFullYear()}年${created.getMonth() + 1}月${created.getDate()}日`;
}
