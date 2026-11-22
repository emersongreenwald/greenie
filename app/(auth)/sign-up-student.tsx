import { useState } from 'react';
import { View, Text, KeyboardAvoidingView, Platform, ScrollView, TouchableOpacity, Linking } from 'react-native';
import { Ionicons } from '@expo/vector-icons';
import { Link, useRouter } from 'expo-router';
import { signUp, getProfile } from '../../services/auth';
import { useAuthStore } from '../../stores/useAuthStore';
import { Button } from '../../components/ui/Button';
import { Input } from '../../components/ui/Input';
import { colors, fonts } from '../../constants/theme';
import { PRIVACY_POLICY_URL } from '../../lib/links';

export default function SignUpStudent() {
  const router = useRouter();
  const { setProfile } = useAuthStore();

  const [fullName, setFullName] = useState('');
  const [schoolName, setSchoolName] = useState('');
  const [graduationYear, setGraduationYear] = useState('');
  const [email, setEmail] = useState('');
  const [password, setPassword] = useState('');
  const [agreed, setAgreed] = useState(false);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  async function handleSignUp() {
    setError('');

    if (!agreed) {
      setError('please confirm you are 13 or older and agree to the privacy policy.');
      return;
    }
    if (!schoolName.trim()) {
      setError('please enter your school name.');
      return;
    }
    const year = parseInt(graduationYear, 10);
    if (isNaN(year) || year < 2024 || year > 2032) {
      setError('please enter a valid graduation year (e.g. 2026).');
      return;
    }

    setLoading(true);
    try {
      const user = await signUp(email.trim(), password, fullName.trim(), 'student', {
        school_name: schoolName.trim(),
        graduation_year: year,
      });
      const profile = await getProfile(user.id);
      setProfile(profile);
      router.replace('/(student)/(tabs)/discover');
    } catch (e) {
      setError((e as any)?.message || String(e));
    } finally {
      setLoading(false);
    }
  }

  return (
    <KeyboardAvoidingView
      className="flex-1 bg-cream"
      behavior={Platform.OS === 'ios' ? 'padding' : 'height'}
    >
      <ScrollView
        contentContainerClassName="px-6 pt-20 pb-12"
        keyboardShouldPersistTaps="handled"
      >
        <Text style={{ fontFamily: fonts.extrabold }} className="text-[28px] text-brand mb-1">
          greenie
        </Text>
        <Text style={{ fontFamily: fonts.bold }} className="text-[24px] text-charcoal mb-1">
          create your account.
        </Text>
        <Text style={{ fontFamily: fonts.regular }} className="text-[#7e9488] text-sm mb-8">
          let's get you started.
        </Text>

        <Input
          placeholder="full name"
          value={fullName}
          onChangeText={setFullName}
          autoCorrect={false}
        />
        <Input
          placeholder="school name (e.g. east hampton high school)"
          value={schoolName}
          onChangeText={setSchoolName}
          autoCorrect={false}
        />
        <Input
          placeholder="graduation year (e.g. 2026)"
          value={graduationYear}
          onChangeText={setGraduationYear}
          keyboardType="number-pad"
          autoCorrect={false}
        />
        <Input
          placeholder="email"
          value={email}
          onChangeText={setEmail}
          autoCapitalize="none"
          autoCorrect={false}
          keyboardType="email-address"
        />
        <Input
          placeholder="password"
          value={password}
          onChangeText={setPassword}
          secureTextEntry
        />

        {/* Under-13 users need verified parental consent (COPPA), so they can't sign up */}
        <TouchableOpacity
          className="flex-row items-start gap-2.5 mb-5"
          onPress={() => setAgreed(!agreed)}
          accessibilityRole="checkbox"
          accessibilityState={{ checked: agreed }}
        >
          <Ionicons
            name={agreed ? 'checkbox' : 'square-outline'}
            size={20}
            color={agreed ? colors.brand.default : colors.text.muted}
          />
          <Text style={{ fontFamily: fonts.regular }} className="flex-1 text-[#4a5e54] text-sm leading-5">
            i'm 13 or older and agree to the{' '}
            <Text
              style={{ fontFamily: fonts.semibold }}
              className="text-brand"
              onPress={() => Linking.openURL(PRIVACY_POLICY_URL)}
            >
              privacy policy
            </Text>
            .
          </Text>
        </TouchableOpacity>

        {error ? (
          <Text style={{ fontFamily: fonts.regular }} className="text-[#dc4f4f] text-sm mb-4">
            {error}
          </Text>
        ) : null}

        <Button
          label="create account"
          loadingLabel="creating account…"
          onPress={handleSignUp}
          loading={loading}
        />

        <View className="flex-row justify-center gap-1 mt-6">
          <Text style={{ fontFamily: fonts.regular }} className="text-[#7e9488] text-sm">
            already have an account?
          </Text>
          <Link href="/(auth)/sign-in">
            <Text style={{ fontFamily: fonts.semibold }} className="text-brand text-sm">sign in</Text>
          </Link>
        </View>
      </ScrollView>
    </KeyboardAvoidingView>
  );
}
