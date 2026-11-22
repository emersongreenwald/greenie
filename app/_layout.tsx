import '../global.css';
import { Stack } from 'expo-router';
import { GestureHandlerRootView } from 'react-native-gesture-handler';
import { useEffect } from 'react';
import { useAuthStore } from '../stores/useAuthStore';
import { PhoneFrame } from '../components/PhoneFrame';
import { DemoBanner } from '../components/DemoBanner';
import { IS_DEMO } from '../lib/demo';
import {
  useFonts,
  Manrope_400Regular,
  Manrope_500Medium,
  Manrope_600SemiBold,
  Manrope_700Bold,
  Manrope_800ExtraBold,
} from '@expo-google-fonts/manrope';

export default function RootLayout() {
  const initialize = useAuthStore((state) => state.initialize);

  const [fontsLoaded] = useFonts({
    'Manrope-Regular':   Manrope_400Regular,
    'Manrope-Medium':    Manrope_500Medium,
    'Manrope-SemiBold':  Manrope_600SemiBold,
    'Manrope-Bold':      Manrope_700Bold,
    'Manrope-ExtraBold': Manrope_800ExtraBold,
  });

  useEffect(() => {
    initialize();
  }, []);

  if (!fontsLoaded) return null;

  return (
    <GestureHandlerRootView style={{ flex: 1 }}>
      <PhoneFrame>
        {IS_DEMO && <DemoBanner />}
        <Stack screenOptions={{ headerShown: false }} />
      </PhoneFrame>
    </GestureHandlerRootView>
  );
}
