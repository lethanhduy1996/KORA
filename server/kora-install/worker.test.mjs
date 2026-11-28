import test from 'node:test';
import assert from 'node:assert/strict';
import worker,{metadata,localIPA,plist,rangeSpec,PART,MAX} from './src/index.mjs';
test('metadata and XML escaping',()=>{
  const m=metadata({name:"A&B <test>",bundleid:"com.example.app",version:"1.0"});
  assert.ok(m);assert.match(plist(m,"https://example.test/a?x=1&y=2"),/A&amp;B &lt;test&gt;/);
  assert.equal(metadata({name:"\u0000",bundleid:"com.example.app",version:"1"}),null);
});
test('edge only private device IPA URL',()=>{
  const suffix=":5555/8e2a06d0-2970-4ca1-a51e-ccbf4de9e7ab.ipa";
  assert.ok(localIPA("http://127.0.0.1"+suffix));
  assert.ok(localIPA("http://192.168.1.10"+suffix));
  assert.equal(localIPA("http://example.com"+suffix),null);
  assert.equal(localIPA("http://127.0.0.1:22/file.ipa"),null);
});
test('range and large-file boundaries',()=>{
  assert.equal(Math.ceil(MAX/PART),160);
  assert.deepEqual(rangeSpec("bytes=10-19",100),{offset:10,length:10});
  assert.deepEqual(rangeSpec("bytes=-10",100),{offset:90,length:10});
  assert.equal(rangeSpec("bytes=100-",100),false);
});
test('health and authentication',async()=>{
  const env={KORA_UPLOAD_TOKEN:"x".repeat(32)};
  const health=await worker.fetch(new Request("https://example.test/health"),env);
  assert.equal(health.status,200);
  const denied=await worker.fetch(new Request("https://example.test/v1/uploads",{method:"POST",body:"{}"}),env);
  assert.equal(denied.status,401);
});
