// Starts Android with no window, times it, and measures its memory.
//   node launcher/start.mjs            no window
//   node launcher/start.mjs --window   with Google's window, for playing
// Press Ctrl+C to shut Android down.
import { launch, isBooted, isRunning, isAlreadyRunning, memoryMB, sleep, stop, LOG_FILE } from './android.mjs';
import { waitForBoot } from './wait-for-boot.mjs';

if (await isAlreadyRunning()) {
  console.error('Android is already running. Close it first.');
  process.exit(1);
}

const startedAt = Date.now();
const child = launch({ showWindow: process.argv.includes('--window') });
console.log('Starting Android...');

let stopping = false;
async function shutDown(code) {
  if (stopping) return;
  stopping = true;
  console.log('Shutting Android down...');
  const stopped = await stop(child);
  console.log(stopped ? 'Stopped.' : `Android is still running (pid ${child.pid}).`);
  process.exit(stopped ? code : 1);
}
process.on('SIGINT', () => shutDown(0));
process.on('SIGTERM', () => shutDown(0));

let result;
try {
  result = await waitForBoot({ isBooted, isRunning: () => isRunning(child), sleep, timeoutMs: 120_000 });
} catch (error) {
  console.error(error.message);
  await shutDown(1);
}

if (!stopping) {
  if (result === 'ready') {
    console.log(`Android is ready in ${((Date.now() - startedAt) / 1000).toFixed(1)} s`);
    child.on('exit', () => { if (!stopping) { console.log('Android closed.'); process.exit(0); } });
    await sleep(20_000); // let it settle before measuring
    if (!stopping) console.log(`Memory: ${await memoryMB(child).catch(() => null) ?? 'could not measure'} MB. Press Ctrl+C to stop.`);
  } else {
    console.error(`Android did not start: ${result}. Details are in ${LOG_FILE}`);
    if (isRunning(child)) await shutDown(1);
    else process.exit(1);
  }
}
