import type { AccountType } from '../types/auth';

export function homeRouteFor(accountType: AccountType) {
  if (accountType === 'student') return '/(student)/(tabs)/discover' as const;
  if (accountType === 'school') return '/(school)/dashboard' as const;
  return '/(org)/dashboard' as const;
}
