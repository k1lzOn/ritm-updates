#!/usr/bin/env node
'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const vm = require('node:vm');

const root = path.resolve(__dirname, '..');
const html = fs.readFileSync(path.join(root, 'ritm/index.html'), 'utf8');
const mainActivity = fs.readFileSync(path.join(root, 'android/app/src/main/java/kz/ritm/app/MainActivity.java'), 'utf8');
const buildScript = fs.readFileSync(path.join(root, 'android/build.sh'), 'utf8');
const alarms = fs.readFileSync(path.join(root, 'android/app/src/main/java/kz/ritm/app/Alarms.java'), 'utf8');

assert.match(html, /<meta charset="UTF-8">/i, 'page declares UTF-8');
assert.match(html, /<textarea[^>]*id="r2Question"[^>]*inputmode="text"[^>]*enterkeyhint="send"/i, 'AI composer requests normal text input and a Send key');
assert.match(mainActivity, /imm\.restartInput\(web\)/, 'native WebView input connection is refreshed');
assert.doesNotMatch(mainActivity, /showSoftInput\s*\(/, 'native refresh never opens the keyboard');
assert.match(mainActivity, /@JavascriptInterface public void refreshTextInput\(\)/, 'navigation can request a safe IME refresh');
assert.match(buildScript, /RITM_APPLICATION_ID/, 'build supports an isolated test package ID');
assert.match(buildScript, /kz\.ritm\.app\.MainActivity/, 'variant manifest keeps the original component namespace');
assert.match(alarms, /getIdentifier\("ic_ritm","drawable",c\.getPackageName\(\)\)/, 'notification icon resolves in either package namespace');
assert.match(html, /ai3Verified=!!x\.connected&&!!verified/, 'AI status is only successful after verification');
assert.match(html, /if\(!ai3Verified\).*Сначала подключи и проверь API/s, 'sending is blocked until the AI check succeeds');

// Exercise the actual sendMessage function from the app with only its native/network
// dependencies stubbed. This catches accidental trim/transliteration before JSON send.
const sendStart = html.indexOf('async function sendMessage(retry=false){');
const sendEnd = html.indexOf("$('r2Send').onclick=()=>sendMessage(false);", sendStart);
assert.ok(sendStart >= 0 && sendEnd > sendStart, 'sendMessage source is present');
const sendSource = html.slice(sendStart, sendEnd);

const input = '  Привет, Ёжик! RU/EN: hello 123 № — 😀 🧪\nстрока с пробелами  ';
const elements = new Map();
for (const id of ['r2Question', 'r2Subject', 'r2Send', 'r2RemovePhoto', 'r2AiError', 'r2AiStatus', 'r2AiModel', 'r2AiStyle']) {
  elements.set(id, { value: '', style: {}, disabled: false, textContent: '', click() {}, classList: { add() {}, remove() {} } });
}
elements.get('r2Question').value = input;
const conversation = { messages: [], subject: '', title: '', updated: 0, renamed: false };
const context = {
  console,
  data: { ritmAiPrefs: { mode: 'auto', style: 'friendly' } },
  ai37Saved: { style: 'friendly' },
  ai3State: { connected: true },
  ai3Verified: true,
  ai39Photos: [],
  ai39Processing: false,
  ai39Frame: 0,
  ai39StreamText: '',
  directGeminiKey: 'test-key',
  busy: false,
  fileText: '',
  fileName: '',
  chat: () => conversation,
  $: id => elements.get(id),
  saveChats() {},
  drawMessages() {},
  showSelectedModel() {},
  setStage() {},
  directGeminiChat: async c => {
    assert.equal(c.messages[0].text, input, 'AI request receives exact Unicode input including edge spaces');
    return { answer: 'Ответ: всё хорошо 💜' };
  },
  syncChat: async () => {},
  setTimeout,
  cancelAnimationFrame() {},
  requestAnimationFrame() {},
  window: {},
};

const runSend = `
(async () => {
  let busy = false, ai39Processing = false, ai39Photos = [], fileText = '', fileName = '';
  let ai39Frame = 0, ai39StreamText = '', ai3Verified = true, ai3State = { connected: true };
  let directGeminiKey = 'test-key';
  const data = { ritmAiPrefs: { mode: 'auto', style: 'friendly' } };
  const ai37Saved = { style: 'friendly' };
  const chat = globalThis.chat;
  const $ = globalThis.$;
  ${sendSource}
  await sendMessage(false);
  globalThis.result = chat().messages[0].text;
})()
`;
vm.runInNewContext(runSend, context).then(() => {
  assert.equal(context.result, input, 'sent message is stored verbatim');

  // Validate the actual Enter handler: composition/229 are reserved for Gboard's IME.
  const listenerAt = html.indexOf("$('r2Question').addEventListener('keydown',e=>{");
  const listenerEnd = html.indexOf(');', listenerAt);
  assert.ok(listenerAt >= 0 && listenerEnd > listenerAt, 'question key handler is present');
  const listener = html.slice(listenerAt, listenerEnd + 1);
  assert.match(html, /compositionstart',\(\)=>\{ai3QuestionComposing=true\}/, 'composition state is tracked explicitly');
  assert.match(listener, /!e\.isComposing&&!ai3QuestionComposing&&e\.keyCode!==229&&!e\.repeat/, 'Enter does not submit mid-composition or repeat');
  assert.match(html, /function setStage\(stage\)[\s\S]*?refreshNativeInputConnection\(\)/, 'AI screen transitions refresh the input connection');
  assert.match(html, /!retry&&!text\.trim\(\)/, 'empty-message validation trims only for emptiness');
  console.log('PASS: Russian/English, whitespace, punctuation, digits, emoji and newlines survive the send path unchanged.');
  console.log('PASS: native IME refresh cannot show the keyboard; composition Enter guard is present.');
}).catch(error => {
  console.error(error);
  process.exitCode = 1;
});
