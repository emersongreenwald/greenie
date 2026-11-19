import { supabase } from '../lib/supabase';
import { IS_DEMO } from '../lib/demo';
import * as demo from './demo/demoDb';
import type { AccountType, Profile } from '../types/auth';

export async function signUp(
  email: string,
  password: string,
  fullName: string,
  accountType: AccountType,
  extra?: { school_name?: string; graduation_year?: number; phone?: string }
) {
  const { data, error } = await supabase.auth.signUp({ email, password });
  if (error) throw error;
  if (!data.user) throw new Error('Sign up failed');

  const { error: profileError } = await supabase.from('profiles').insert({
    id: data.user.id,
    account_type: accountType,
    full_name: fullName,
    ...extra,
  });
  if (profileError) throw profileError;

  return data.user;
}

export async function signIn(email: string, password: string) {
  const { data, error } = await supabase.auth.signInWithPassword({ email, password });
  if (error) throw error;
  return data.user;
}

export async function signOut() {
  if (IS_DEMO) return;
  const { error } = await supabase.auth.signOut();
  if (error) throw error;
}

export async function getProfile(userId: string): Promise<Profile> {
  if (IS_DEMO) return demo.getProfile(userId);
  const { data, error } = await supabase
    .from('profiles')
    .select('*')
    .eq('id', userId)
    .single();
  if (error) throw error;
  return data;
}

// Apple requires in-app account deletion. The database function removes the user's data
// and their login in one step.
export async function deleteAccount(): Promise<void> {
  if (IS_DEMO) return;
  const { error } = await supabase.rpc('delete_my_account');
  if (error) throw error;
  await supabase.auth.signOut();
}

// Reset uses an emailed code instead of a link, so the app doesn't need deep linking.
export async function sendPasswordResetCode(email: string): Promise<void> {
  const { error } = await supabase.auth.resetPasswordForEmail(email);
  if (error) throw error;
}

export async function resetPasswordWithCode(email: string, code: string, newPassword: string) {
  const { data, error } = await supabase.auth.verifyOtp({ email, token: code, type: 'recovery' });
  if (error) throw error;
  if (!data.user) throw new Error('reset failed');

  const { error: updateError } = await supabase.auth.updateUser({ password: newPassword });
  if (updateError) throw updateError;
  return data.user;
}
