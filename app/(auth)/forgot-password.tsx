import { useState } from 'react';
import { Text, KeyboardAvoidingView, Platform, ScrollView, TouchableOpacity } from 'react-native';
import { useRouter } from 'expo-router';
import { Ionicons } from '@expo/vector-icons';
import { sendPasswordResetCode, resetPasswordWithCode, getProfile } from '../../services/auth';
import { useAuthStore } from '../../stores/useAuthStore';
import { Button } from '../../components/ui/Button';
import { Input } from '../../components/ui/Input';
import { colors, fonts } from '../../constants/theme';
import { homeRouteFor } from '../../lib/routes';

export default function ForgotPassword() {
  const router = useRouter();
  const { setProfile } = useAuthStore();

  const [email, setEmail] = useState('');
  const [code, setCode] = useState('');
  const [newPassword, setNewPassword] = useState('');
  const [codeSent, setCodeSent] = useState(false);
  const [error, setError] = useState('');
  const [loading, setLoading] = useState(false);

  async function handleSendCode() {
    setError('');
    if (!email.trim()) {
      setError('please enter your email.');
      return;
    }
    setLoading(true);
    try {
      await sendPasswordResetCode(email.trim());
      setCodeSent(true);
    } catch (e) {
      setError((e as any)?.message || 'could not send the code.');
    } finally {
      setLoading(false);
    }
  }

  async function handleReset() {
    setError('');
    if (newPassword.length < 6) {
      setError('your new password needs at least 6 characters.');
      return;
    }
    setLoading(true);
    try {
      const user = await resetPasswordWithCode(email.trim(), code.trim(), newPassword);
      const profile = await getProfile(user.id);
      setProfile(profile);
      router.replace(homeRouteFor(profile.account_type));
    } catch (e) {
      setError((e as any)?.message || 'that code did not work.');
    } finally {
      setLoading(false);
    }
  }

  return (
    <KeyboardAvoidingView
      className="flex-1 bg-cream"
      behavior={Platform.OS === 'ios' ? 'padding' : 'height'}
    >
      <ScrollView contentContainerClassName="px-6 pt-16 pb-12" keyboardShouldPersistTaps="handled">
        <TouchableOpacity className="flex-row items-center gap-1 mb-6" onPress={() => router.back()}>
          <Ionicons name="arrow-back" size={16} color={colors.brand.default} />
          <Text style={{ fontFamily: fonts.medium }} className="text-brand text-sm">back</Text>
        </TouchableOpacity>

        <Text style={{ fontFamily: fonts.bold }} className="text-[24px] text-charcoal mb-1">
          reset your password.
        </Text>
        <Text style={{ fontFamily: fonts.regular }} className="text-[#7e9488] text-sm mb-8">
          {codeSent
            ? `we sent a code to ${email.trim()}. enter it below with your new password.`
            : "enter your email and we'll send you a code."}
        </Text>

        <Input
          placeholder="email"
          value={email}
          onChangeText={setEmail}
          autoCapitalize="none"
          autoCorrect={false}
          keyboardType="email-address"
          editable={!codeSent}
        />

        {codeSent && (
          <>
            <Input
              placeholder="code from your email"
              value={code}
              onChangeText={setCode}
              keyboardType="number-pad"
              autoCorrect={false}
            />
            <Input
              placeholder="new password"
              value={newPassword}
              onChangeText={setNewPassword}
              secureTextEntry
            />
          </>
        )}

        {error ? (
          <Text style={{ fontFamily: fonts.regular }} className="text-[#dc4f4f] text-sm mb-4">
            {error}
          </Text>
        ) : null}

        {codeSent ? (
          <Button label="reset password" loadingLabel="resetting…" onPress={handleReset} loading={loading} />
        ) : (
          <Button label="send code" loadingLabel="sending…" onPress={handleSendCode} loading={loading} />
        )}
      </ScrollView>
    </KeyboardAvoidingView>
  );
}
