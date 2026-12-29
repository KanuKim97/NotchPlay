const vm = require('node:vm'), assert = require('node:assert/strict'), fs = require('node:fs');
const {generateKeyPairSync,privateDecrypt,webcrypto} = require('node:crypto');
const js = fs.readFileSync('Browser/send.js','utf8');
const template = process.env.SETUP_HTML ? fs.readFileSync(process.env.SETUP_HTML,'utf8') :
  fs.readFileSync('Browser/setup.html','utf8').replace('__SCRIPT__',()=>JSON.stringify(js));
const url = 'https://www.youtube.com/watch?v=M7lc1UVf-VE';
const scheme = process.env.HANDOFF_SCHEME || 'notchplay-dev';
function bookmark(key) {
  const anchor={},code={},copy={},main={};
  const setup = key ? template.replaceAll('__PUBLIC_KEY__',key) : template;
  vm.runInNewContext(setup.split('<script>')[1].split('</script>')[0], {
    document:{querySelector:s=>({'#send':anchor,'#code':code,'#copy':copy,main})[s]}
  });
  if (!key) { assert.ok(!anchor.href && !code.value); return; }
  assert.equal(anchor.href,code.value);
  return decodeURIComponent(anchor.href.slice(11));
}
async function send(script,href=url,opts={}) {
  let stopped=false,exit=false;
  const video={currentTime:73.6,readyState:4,isConnected:true,paused:!!opts.paused,muted:true,volume:.34,
    playbackRate:1.25,duration:1000,closest:()=>opts.ad,pause(){stopped=true}};
  const context={URL,URLSearchParams,location:{href},alert(){},TextEncoder,atob,btoa,crypto:webcrypto,
    document:{pictureInPictureElement:video,exitPictureInPicture(){exit=true;return Promise.resolve()},querySelectorAll(){return [video]}}};
  const pending=vm.runInNewContext(script,context);
  if (opts.navigate) context.location.href=url+'&next=1';
  await pending;
  assert.equal(stopped,exit);
  if (!stopped) assert.ok(!context.location.href.startsWith('notchplay'));
  return stopped ? context.location.href : null;
}
(async()=>{
  // The Swift interop test supplies only a disposable public key.
  if (process.argv[2]==='--encrypt') {
    const sealed=await send(bookmark(process.argv[3]));
    assert.ok(sealed);
    process.stdout.write(sealed);
    return;
  }
  bookmark(null);
  const {privateKey,publicKey} = generateKeyPairSync('rsa',{modulusLength:2048});
  const script = bookmark(publicKey.export({format:'der',type:'spki'}).toString('base64'));
  const first=await send(script);
  assert.ok(first.startsWith(scheme+'://play?box='));
  assert.match(first.split('?')[1],/^box=[A-Za-z0-9_-]{342}$/);
  assert.ok(!first.includes('M7lc1UVf-VE'));
  assert.notEqual(first,await send(script));
  const decrypt=dest=>privateDecrypt({key:privateKey,oaepHash:'sha256'},
    Buffer.from(new URL(dest).searchParams.get('box'),'base64url')).toString();
  assert.equal(decrypt(first),scheme+'://play?v=M7lc1UVf-VE&t=73&play=1&muted=1&volume=34&rate=1.25');
  assert.match(decrypt(await send(script,url,{paused:true})),/play=0/);
  assert.equal(await send(script,url,{ad:true}),null);
  assert.equal(await send(script,url,{navigate:true}),null);
  assert.equal(await send(script,url.replace('youtube.com','youtube.com.example.org')),null);
  assert.equal(await send(script,url.replace('https:','http:')),null);
  assert.equal(await send(script,'https://www.youtube.com/'),null);
  assert.equal(await send(bookmark('invalid')),null);
  console.log('Encrypted bookmark, binding, navigation and failure checks passed');
})().catch(error=>{console.error(error);process.exitCode=1});
