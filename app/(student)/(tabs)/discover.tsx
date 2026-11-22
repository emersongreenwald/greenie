import { useCallback, useEffect, useRef, useState } from 'react';
import { View, Text, ActivityIndicator } from 'react-native';
import Animated, { FadeInDown, FadeOut } from 'react-native-reanimated';
import { useFocusEffect, useRouter } from 'expo-router';
import { SwipeCard } from '../../../components/SwipeCard';
import { OpportunityCard } from '../../../components/OpportunityCard';
import { getOpportunities, getStudentSignups, signUpForOpportunity } from '../../../services/opportunities';
import { useAuthStore } from '../../../stores/useAuthStore';
import { showMessage } from '../../../lib/dialogs';
import { colors, fonts } from '../../../constants/theme';
import type { Opportunity } from '../../../types/opportunity';

export default function Discover() {
  const router = useRouter();
  const { profile } = useAuthStore();
  // Cards not yet swiped; the top card is deck[0]
  const [deck, setDeck] = useState<Opportunity[]>([]);
  const [loading, setLoading] = useState(true);
  const hasLoaded = useRef(false);
  const [joinedTitle, setJoinedTitle] = useState<string | null>(null);
  const toastTimer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(() => {
    if (!profile) return;
    Promise.all([getOpportunities(), getStudentSignups(profile.id)])
      .then(([opps, joined]) => setDeck(opps.filter((o) => !joined.includes(o.id))))
      .catch(console.error)
      .finally(() => {
        hasLoaded.current = true;
        setLoading(false);
      });
  }, [profile?.id]);

  // Joining from the detail screen should take that card out of the deck when the student comes back
  useFocusEffect(
    useCallback(() => {
      if (!profile || !hasLoaded.current) return;
      getStudentSignups(profile.id)
        .then((joined) => setDeck((d) => d.filter((o) => !joined.includes(o.id))))
        .catch(console.error);
    }, [profile?.id])
  );

  function handleSwipeLeft() {
    setDeck((d) => d.slice(1));
  }

  // Advance right away so the next card doesn't wait on the network
  function handleSwipeRight() {
    const opportunity = deck[0];
    setDeck((d) => d.slice(1));
    if (!profile) return;
    setJoinedTitle(opportunity.title);
    if (toastTimer.current) clearTimeout(toastTimer.current);
    toastTimer.current = setTimeout(() => setJoinedTitle(null), 1800);
    signUpForOpportunity(opportunity.id, profile.id).catch((e) => {
      setJoinedTitle(null);
      showMessage("couldn't join", e?.message ?? 'please try again from the event page.');
    });
  }

  function handleTap() {
    router.push(`/(student)/opportunity/${deck[0].id}`);
  }

  const joinedToast = joinedTitle && (
    <Animated.View
      entering={FadeInDown.duration(200)}
      exiting={FadeOut.duration(200)}
      className="absolute self-center bottom-14 bg-brand rounded-full px-5 py-3 flex-row items-center"
    >
      <Text style={{ fontFamily: fonts.bold }} className="text-white text-sm" numberOfLines={1}>
        ✓ joined {joinedTitle}
      </Text>
    </Animated.View>
  );

  if (loading) {
    return (
      <View className="flex-1 items-center justify-center bg-cream">
        <ActivityIndicator color={colors.brand.default} />
      </View>
    );
  }

  if (deck.length === 0) {
    return (
      <View className="flex-1 items-center justify-center bg-cream px-8">
        <Text style={{ fontFamily: fonts.bold }} className="text-[22px] text-charcoal mb-3">
          you're all caught up
        </Text>
        <Text style={{ fontFamily: fonts.regular }} className="text-[#7e9488] text-sm text-center">
          no more opportunities right now.{'\n'}check back soon.
        </Text>
        {joinedToast}
      </View>
    );
  }

  return (
    <View className="flex-1 bg-cream">
      <View className="pt-16 pb-4 px-6">
        <Text style={{ fontFamily: fonts.extrabold }} className="text-[28px] text-brand">
          greenie
        </Text>
        <Text style={{ fontFamily: fonts.regular }} className="text-xs text-[#7e9488] mt-0.5">
          swipe right to join · tap to learn more
        </Text>
      </View>

      <View className="flex-1 items-center justify-center">
        <SwipeCard
          key={deck[0].id}
          onSwipeLeft={handleSwipeLeft}
          onSwipeRight={handleSwipeRight}
          onTap={handleTap}
          behind={deck[1] && <OpportunityCard opportunity={deck[1]} />}
          isFull={
            deck[0].capacity != null &&
            (deck[0].signup_count ?? 0) >= deck[0].capacity!
          }
        >
          <OpportunityCard opportunity={deck[0]} />
        </SwipeCard>
      </View>

      {joinedToast}

      <View className="pb-4 items-center">
        <Text style={{ fontFamily: fonts.regular }} className="text-xs text-[#7e9488]">
          {deck.length} remaining
        </Text>
      </View>
    </View>
  );
}
