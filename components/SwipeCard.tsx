import { ReactNode, useEffect } from 'react';
import { Platform, Text, TouchableOpacity, View } from 'react-native';
import Animated, {
  Extrapolation,
  interpolate,
  useAnimatedStyle,
  useSharedValue,
  withSequence,
  withSpring,
  withTiming,
  withDelay,
} from 'react-native-reanimated';
import { GestureDetector, useCompetingGestures, usePanGesture, useTapGesture } from 'react-native-gesture-handler';
import { scheduleOnRN } from 'react-native-worklets';
import { Ionicons } from '@expo/vector-icons';
import { colors, fonts } from '../constants/theme';

// Sized from the card, not the window: on a desktop browser the window is ~1440px wide,
// which made the threshold impossible to reach inside the phone frame.
const CARD_WIDTH = 320; // OpportunityCard's w-80
const SWIPE_THRESHOLD = CARD_WIDTH * 0.3;
// A quick flick counts as a swipe even if the card hasn't travelled far
const FLICK_VELOCITY = 800;
const SWIPE_OUT_DISTANCE = CARD_WIDTH * 2;
const SWIPE_OUT_DURATION = 220;
const SPRING_BACK = { damping: 18, stiffness: 220 };
const IS_WEB = Platform.OS === 'web';

interface SwipeCardProps {
  children: ReactNode;
  // The next card, rendered underneath so it can grow into place as this one is dragged away
  behind?: ReactNode;
  onSwipeLeft: () => void;
  onSwipeRight: () => void;
  onTap: () => void;
  isFull?: boolean;
}

// Gestures and animations run on the UI thread, so the card tracks the finger even while JS is busy.
export function SwipeCard({ children, behind, onSwipeLeft, onSwipeRight, onTap, isFull = false }: SwipeCardProps) {
  const translateX = useSharedValue(0);
  const translateY = useSharedValue(0);
  const fullMessageOpacity = useSharedValue(0);
  // Blocks a second swipe (e.g. a double-clicked button) while the card is flying out
  const isSwiping = useSharedValue(false);
  const isFullShared = useSharedValue(isFull);

  useEffect(() => {
    isFullShared.value = isFull;
  }, [isFull]);

  function finishSwipe(direction: 'left' | 'right') {
    direction === 'right' ? onSwipeRight() : onSwipeLeft();
  }

  function attemptSwipe(direction: 'left' | 'right') {
    'worklet';
    if (isSwiping.value) return;
    if (direction === 'right' && isFullShared.value) {
      translateX.value = withSpring(0, SPRING_BACK);
      translateY.value = withSpring(0, SPRING_BACK);
      fullMessageOpacity.value = withSequence(
        withTiming(1, { duration: 180 }),
        withDelay(1200, withTiming(0, { duration: 300 }))
      );
      return;
    }
    isSwiping.value = true;
    translateX.value = withTiming(
      direction === 'right' ? SWIPE_OUT_DISTANCE : -SWIPE_OUT_DISTANCE,
      { duration: SWIPE_OUT_DURATION },
      (finished) => {
        if (finished) scheduleOnRN(finishSwipe, direction);
      }
    );
  }

  const pan = usePanGesture({
    minDistance: 6,
    onUpdate: (e) => {
      'worklet';
      if (isSwiping.value) return;
      translateX.value = e.translationX;
      translateY.value = e.translationY * 0.4;
    },
    onDeactivate: (e) => {
      'worklet';
      if (isSwiping.value) return;
      if (e.translationX > SWIPE_THRESHOLD || e.velocityX > FLICK_VELOCITY) {
        attemptSwipe('right');
      } else if (e.translationX < -SWIPE_THRESHOLD || e.velocityX < -FLICK_VELOCITY) {
        attemptSwipe('left');
      } else {
        translateX.value = withSpring(0, SPRING_BACK);
        translateY.value = withSpring(0, SPRING_BACK);
      }
    },
  });

  const tap = useTapGesture({
    onActivate: () => {
      'worklet';
      if (!isSwiping.value) scheduleOnRN(onTap);
    },
  });

  const gesture = useCompetingGestures(pan, tap);

  const cardStyle = useAnimatedStyle(() => ({
    transform: [
      { translateX: translateX.value },
      { translateY: translateY.value },
      { rotate: `${interpolate(translateX.value, [-CARD_WIDTH, 0, CARD_WIDTH], [-12, 0, 12])}deg` },
    ],
  }));

  const behindStyle = useAnimatedStyle(() => {
    const progress = interpolate(Math.abs(translateX.value), [0, SWIPE_THRESHOLD * 1.5], [0, 1], Extrapolation.CLAMP);
    return {
      opacity: 0.5 + progress * 0.5,
      transform: [{ scale: 0.94 + progress * 0.06 }],
    };
  });

  const joinStyle = useAnimatedStyle(() => ({
    opacity: interpolate(translateX.value, [0, SWIPE_THRESHOLD], [0, 1], Extrapolation.CLAMP),
  }));

  const skipStyle = useAnimatedStyle(() => ({
    opacity: interpolate(translateX.value, [-SWIPE_THRESHOLD, 0], [1, 0], Extrapolation.CLAMP),
  }));

  const fullStyle = useAnimatedStyle(() => ({ opacity: fullMessageOpacity.value }));

  return (
    <View className={IS_WEB ? 'items-center select-none cursor-grab' : 'items-center'}>
      {behind && (
        <Animated.View style={[{ position: 'absolute' }, behindStyle]} pointerEvents="none">
          {behind}
        </Animated.View>
      )}

      <GestureDetector gesture={gesture}>
        <Animated.View style={cardStyle}>
          {children}

          {/* Join badge — suppressed when full */}
          {!isFull && (
            <Animated.View
              style={[
                {
                  position: 'absolute',
                  top: 20,
                  left: 20,
                  transform: [{ rotate: '-12deg' }],
                  borderWidth: 2.5,
                  borderColor: colors.brand.default,
                  borderRadius: 8,
                  paddingHorizontal: 12,
                  paddingVertical: 5,
                  backgroundColor: colors.white,
                },
                joinStyle,
              ]}
            >
              <Text style={{ fontFamily: fonts.extrabold, fontSize: 16, color: colors.brand.default }}>
                join
              </Text>
            </Animated.View>
          )}

          {/* Skip badge */}
          <Animated.View
            style={[
              {
                position: 'absolute',
                top: 20,
                right: 20,
                transform: [{ rotate: '12deg' }],
                borderWidth: 2.5,
                borderColor: '#a09488',
                borderRadius: 8,
                paddingHorizontal: 12,
                paddingVertical: 5,
                backgroundColor: colors.white,
              },
              skipStyle,
            ]}
          >
            <Text style={{ fontFamily: fonts.extrabold, fontSize: 16, color: '#a09488' }}>
              skip
            </Text>
          </Animated.View>

          {/* "Full" message — fades in and out when user tries to swipe right on a full card */}
          <Animated.View
            style={[
              {
                position: 'absolute',
                top: 20,
                left: 20,
                transform: [{ rotate: '-12deg' }],
                borderWidth: 2.5,
                borderColor: colors.error,
                borderRadius: 8,
                paddingHorizontal: 12,
                paddingVertical: 5,
                backgroundColor: colors.white,
              },
              fullStyle,
            ]}
          >
            <Text style={{ fontFamily: fonts.extrabold, fontSize: 16, color: colors.error }}>
              full
            </Text>
          </Animated.View>
        </Animated.View>
      </GestureDetector>

      {IS_WEB && (
        // Absolute so the buttons don't change the card's height, which discover uses to center the stack
        <View className="absolute flex-row gap-6 mt-5" style={{ top: '100%' }}>
          <TouchableOpacity
            onPress={() => attemptSwipe('left')}
            className="w-14 h-14 rounded-full bg-white items-center justify-center border border-[#e0d9d0] cursor-pointer"
            accessibilityLabel="skip"
          >
            <Ionicons name="close" size={26} color="#a09488" />
          </TouchableOpacity>
          <TouchableOpacity
            onPress={() => attemptSwipe('right')}
            className="w-14 h-14 rounded-full bg-brand items-center justify-center cursor-pointer"
            accessibilityLabel="join"
          >
            <Ionicons name="checkmark" size={26} color={colors.white} />
          </TouchableOpacity>
        </View>
      )}
    </View>
  );
}
