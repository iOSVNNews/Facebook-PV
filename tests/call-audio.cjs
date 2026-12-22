const fs = require('node:fs');
const assert = require('node:assert/strict');
const load = path => fs.readFileSync('src/Features/' + path, 'utf8').replace(/\/\/[^\n]*/g, '');
const audio = load('Audio/FBPAudioFocus.xm');
const calls = load('Calls/FBPCallBlocker.xm');
assert.doesNotMatch(audio, /gExclusive|\[\w+\s+setCategory\s*:/);
// The only deactivation is the hand-back, and it is call-guarded.
assert.equal((audio.match(/setActive\s*:/g)||[]).length, 1);
const handBack = audio.split('static void FBPHandBackAudio')[1].split('\n}')[0];
assert.match(handBack, /FBPNoActiveCall\(\)/);
assert.match(handBack, /AVAudioSessionModeDefault/);
assert.match(handBack, /FBPIsPlayback\(session\.category\)/);
// Facebook never ends or answers a call here; it keeps quiet about one, and only
// when Messenger is there to ring and no call push obliges Facebook to report it.
assert.doesNotMatch(calls, /CXEndCallAction|CXAnswerCallAction|performEndCall/);
assert.match(calls, /if \(!FBPEnabled\(FBPKeyBlockCalls\)\) return NO/);
assert.match(calls, /if \(!\[UIApplication\.sharedApplication canOpenURL:messenger\]\) return NO/);
assert.match(calls, /if \(atomic_load\(&gCallPushesOff\) && FBPMessengerTakesCalls\(\)\)/);
assert.equal((calls.match(/completion\(nil\)/g)||[]).length, 1);
assert.match(calls, /%orig\(desiredPushTypes\)/);
assert.equal((audio.match(/FBPAllowsMediaAdjustment\(self, category,/g)||[]).length,4);
assert.match(audio, /if \(!call\.hasEnded\) return NO/);
assert.match(audio, /return FBPNoActiveCall\(\) && !\[FBPReelsPiP isActive\]/);
assert.match(audio, /if \(!FBPIsPlayback\(requested\)/);
assert.match(audio, /if \(!\[session.mode isEqualToString:AVAudioSessionModeDefault\]\) return NO/);
const reset = audio.split('static void FBPResetPlaybackIntent')[1].split('}')[0];
assert.doesNotMatch(reset, /AVAudioSession|%orig/);
console.log('Call audio source checks passed');
