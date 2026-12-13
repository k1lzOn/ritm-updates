import { createClient } from 'npm:@supabase/supabase-js@2';

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
  'Content-Type': 'application/json',
};
const json = (status: number, body: Record<string, unknown>) =>
  new Response(JSON.stringify(body), { status, headers: corsHeaders });

Deno.serve(async (req) => {
  if (req.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (req.method !== 'POST') return json(405, { error: 'POST required' });

  const authHeader = req.headers.get('Authorization');
  if (!authHeader?.startsWith('Bearer ')) return json(401, { error: 'Authentication required' });

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !anonKey || !serviceKey) return json(500, { error: 'Server Supabase credentials are not configured' });

  const callerClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authHeader } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: { user: caller }, error: authError } = await callerClient.auth.getUser();
  if (authError || !caller) return json(401, { error: 'Invalid user session' });

  const { data: adminRole, error: roleError } = await callerClient
    .from('user_roles')
    .select('role')
    .eq('user_id', caller.id)
    .eq('role', 'admin')
    .eq('is_active', true)
    .maybeSingle();
  if (roleError || !adminRole) return json(403, { error: 'Administrator role required' });

  let payload: { user_id?: unknown; status?: unknown };
  try {
    payload = await req.json();
  } catch {
    return json(400, { error: 'Invalid JSON body' });
  }
  const userId = typeof payload.user_id === 'string' ? payload.user_id : '';
  const status = payload.status;
  if (!/^[0-9a-f]{8}-[0-9a-f]{4}-[1-8][0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$/i.test(userId)) {
    return json(400, { error: 'Invalid user UUID' });
  }
  if (!['active', 'suspended', 'disabled'].includes(String(status))) {
    return json(400, { error: 'Unsupported account status' });
  }

  const adminClient = createClient(supabaseUrl, serviceKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: profile, error: profileReadError } = await adminClient
    .from('profiles')
    .select('account_status')
    .eq('id', userId)
    .maybeSingle();
  if (profileReadError) return json(500, { error: 'Could not load profile status' });
  if (!profile) return json(404, { error: 'Profile not found' });

  const nextStatus = String(status);
  const { error: profileWriteError } = await adminClient
    .from('profiles')
    .update({ account_status: nextStatus })
    .eq('id', userId);
  if (profileWriteError) return json(409, { error: profileWriteError.message });

  const { error: authWriteError } = await adminClient.auth.admin.updateUserById(userId, {
    ban_duration: nextStatus === 'active' ? 'none' : '876000h',
  });
  if (authWriteError) {
    await adminClient.from('profiles').update({ account_status: profile.account_status }).eq('id', userId);
    return json(502, { error: 'Auth ban update failed; profile status was rolled back' });
  }
  return json(200, { user_id: userId, status: nextStatus });
});
