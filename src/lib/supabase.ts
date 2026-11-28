import { createClient } from '@supabase/supabase-js';
import { supabaseUrlOrNull, withPreviewGuard } from './dbGuard';

// プレビューで検証用の印がなければ null（本番の DB につながない）
const supabaseUrl = supabaseUrlOrNull();
const supabaseAnonKey = process.env.NEXT_PUBLIC_SUPABASE_ANON_KEY;

export const supabase = supabaseUrl && supabaseAnonKey
  // プレビューでは、つながった DB が検証用だと確かめてから通信する（本番・開発ではいつもどおり）
  ? createClient(supabaseUrl, supabaseAnonKey, withPreviewGuard(undefined))
  : null;
