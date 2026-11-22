import { Stack } from 'expo-router';

// Detail screens sit in this stack above the tabs. As hidden tabs, SDK 58's router
// redirected them back to the first visible tab, so tapping a card reopened discover.
export default function StudentLayout() {
  return <Stack screenOptions={{ headerShown: false }} />;
}
