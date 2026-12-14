// Node 20+; local single-use OAuth authorization. Do not share or commit the resulting token.
import {createServer} from 'node:http';
import {randomBytes} from 'node:crypto';
const id=process.env.SPOTIFY_CLIENT_ID, secret=process.env.SPOTIFY_CLIENT_SECRET;
if(!id||!secret){console.error('Defina SPOTIFY_CLIENT_ID e SPOTIFY_CLIENT_SECRET no ambiente.');process.exit(1);}
const redirect='http://127.0.0.1:8888/callback', state=randomBytes(32).toString('hex');
const params=new URLSearchParams({client_id:id,response_type:'code',redirect_uri:redirect,state,scope:'user-read-playback-state user-modify-playback-state'});
const server=createServer(async(req,res)=>{
 const u=new URL(req.url,redirect);
 if(u.pathname!=='/callback'){res.writeHead(404).end();return;}
 if(u.searchParams.get('state')!==state){res.writeHead(400).end('Estado invalido.');return;}
 try{
 const code=u.searchParams.get('code'); if(!code)throw Error('Autorizacao negada.');
 const r=await fetch('https://accounts.spotify.com/api/token',{method:'POST',headers:{Authorization:'Basic '+Buffer.from(id+':'+secret).toString('base64'),'Content-Type':'application/x-www-form-urlencoded'},body:new URLSearchParams({grant_type:'authorization_code',code,redirect_uri:redirect})});
 const data=await r.json(); if(!r.ok||!data.refresh_token)throw Error('Falha na troca do codigo: '+r.status);
 console.log('\nREFRESH TOKEN (privado, use em wrangler secret put SPOTIFY_REFRESH_TOKEN):\n'+data.refresh_token+'\n');
 res.writeHead(200,{'Content-Type':'text/plain; charset=utf-8'}).end('Autorizado. Volte ao terminal.');
 }catch(e){console.error(e.message);res.writeHead(400).end('Falha na autorizacao.');}
 finally{server.close();}
});
server.listen(8888,'127.0.0.1',()=>console.log('Abra no navegador:\nhttps://accounts.spotify.com/authorize?'+params));
