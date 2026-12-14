let token = null;
let expires = 0;
const json = (body, status = 200, extra = {}) => Response.json(body, {status, headers: {'Cache-Control':'no-store', ...extra}});
async function accessToken(env, force = false) {
  if (!force && token && Date.now() < expires) return token;
  const r = await fetch('https://accounts.spotify.com/api/token', {
    method: 'POST',
    headers: {'Authorization': 'Basic ' + btoa(env.SPOTIFY_CLIENT_ID + ':' + env.SPOTIFY_CLIENT_SECRET), 'Content-Type':'application/x-www-form-urlencoded'},
    body: new URLSearchParams({grant_type:'refresh_token',refresh_token:env.SPOTIFY_REFRESH_TOKEN})
  });
  if (!r.ok) throw new Error('Spotify authorization failed');
  const data = await r.json();
  token = data.access_token; expires = Date.now() + Math.max(0,data.expires_in-60)*1000;
  return token;
}
async function spotify(env,path,method='GET') {
  const send = async (force) => fetch('https://api.spotify.com/v1/me/player'+path,{method,headers:{Authorization:'Bearer '+await accessToken(env,force)}});
  let response = await send(false);
  if (response.status===401) response = await send(true);
  return response;
}
export function volumeState(device) {
  const volume = device?.volume_percent;
  const known = Number.isInteger(volume) && volume >= 0 && volume <= 100;
  return {volume:known ? volume : null, volumeSupported:known && device.supports_volume === true && !device.is_restricted && !!device.id};
}
export function volumeTarget(volume, direction) {
  return Math.max(0, Math.min(100, volume + direction * 5));
}
export function normalizeState(data) {
  const item = data?.item;
  if (!item || item.type !== 'track' || item.is_local) return {active:false};
  const images = [...(item.album?.images ?? [])].filter(x=>x.url?.startsWith('https://'));
  const image = images.sort((a,b)=>Math.abs((a.width??300)-200)-Math.abs((b.width??300)-200))[0];
  return {active:true,title:item.name??'',artist:(item.artists??[]).map(a=>a.name).join(', '),playing:!!data.is_playing,position:Math.max(0,data.progress_ms??0),duration:Math.max(0,item.duration_ms??0),cover:image?.url??'',url:item.external_urls?.spotify??'',...volumeState(data.device)};
}
const commands = {play:['/play','PUT'],pause:['/pause','PUT'],next:['/next','POST'],previous:['/previous','POST']};
function failure(r) {
  const retry = r.headers.get('Retry-After');
  return json({error:'spotify_request_failed',status:r.status},r.status,retry?{'Retry-After':retry}:{});
}
export default {async fetch(request,env) {
  if (!env.WATCH_TOKEN || request.headers.get('Authorization') !== 'Bearer '+env.WATCH_TOKEN) return json({error:'unauthorized'},401);
  if (!env.SPOTIFY_CLIENT_ID || !env.SPOTIFY_CLIENT_SECRET || !env.SPOTIFY_REFRESH_TOKEN) return json({error:'not_configured'},503);
  const path = new URL(request.url).pathname;
  try {
    if (path==='/state' && request.method==='GET') {
      const r = await spotify(env,'');
      if (r.status===204) return json({active:false});
      if (!r.ok) return failure(r);
      return json(normalizeState(await r.json()));
    }
    if (path.startsWith('/command/') && request.method==='POST') {
      const name = path.slice('/command/'.length);
      if (name === 'volume-up' || name === 'volume-down') {
        const state = await spotify(env,'');
        if (state.status === 204) return json({error:'volume_unavailable'},409);
        if (!state.ok) return failure(state);
        const {device} = await state.json();
        const {volume,volumeSupported} = volumeState(device);
        if (!volumeSupported) return json({error:'volume_unavailable'},409);
        const target = volumeTarget(volume,name === 'volume-up' ? 1 : -1);
        if (target !== volume) {
          const r = await spotify(env,'/volume?'+new URLSearchParams({volume_percent:String(target),device_id:device.id}),'PUT');
          if (!r.ok) return failure(r);
        }
        return json({ok:true});
      }
      if (!Object.hasOwn(commands,name)) return json({error:'unknown_command'},404);
      const [endpoint,method] = commands[name];
      const r = await spotify(env,endpoint,method);
      if (!r.ok) return failure(r);
      return json({ok:true});
    }
    return json({error:'not_found'},404);
  } catch {return json({error:'upstream_unavailable'},502);}
}};
