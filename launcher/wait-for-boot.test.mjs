// Checks waitForBoot with a pretend Android and a pretend clock, so it takes no real time.
import test from 'node:test';
import assert from 'node:assert/strict';
import { waitForBoot } from './wait-for-boot.mjs';

function pretendAndroid(t, { bootsAfter = Infinity, crashesAfter = Infinity }) {
  t.mock.timers.enable({ apis: ['Date'], now: 0 });
  let time = 0, questions = 0;
  const pass = (ms) => { time += ms; t.mock.timers.setTime(time); };
  return {
    options: {
      timeoutMs: 60_000,
      isRunning: () => time < crashesAfter,
      isBooted: async () => {
        if (++questions > 2000) throw new Error('Asked more than 2000 times. Is there a sleep in your loop, and does it ever give up?');
        pass(20); // a real question takes a moment too
        return time >= bootsAfter && time < crashesAfter;
      },
      sleep: async (ms) => { assert.ok(ms > 0, 'sleep needs a number above 0'); pass(ms); },
    },
    time: () => time,
    questions: () => questions,
  };
}

test('says ready soon after Android boots', async (t) => {
  const android = pretendAndroid(t, { bootsAfter: 14_000 });
  assert.equal(await waitForBoot(android.options), 'ready');
  assert.ok(android.time() < 16_500, `noticed too late: ${android.time()} ms`);
});

test('pauses between questions', async (t) => {
  const android = pretendAndroid(t, { bootsAfter: 14_000 });
  await waitForBoot(android.options);
  assert.ok(android.questions() <= 150, `asked ${android.questions()} times in 14 seconds`);
});

test('gives up when Android never boots', async (t) => {
  const android = pretendAndroid(t, {});
  assert.equal(await waitForBoot(android.options), 'timeout');
  assert.ok(android.time() >= 59_000 && android.time() < 63_000, `gave up at ${android.time()} ms, expected about 60000`);
});

test('notices a crash without waiting for the timeout', async (t) => {
  const android = pretendAndroid(t, { crashesAfter: 5_000 });
  assert.equal(await waitForBoot(android.options), 'crashed');
  assert.ok(android.time() < 8_000, `noticed too late: ${android.time()} ms`);
});
