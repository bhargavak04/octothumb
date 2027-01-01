// Waits until Android has finished starting.
// Returns 'ready', 'crashed' (the emulator stopped) or 'timeout' (we waited too long).
//
// Check it:  node --test launcher/wait-for-boot.test.mjs

export async function waitForBoot({ isBooted, isRunning, sleep, timeoutMs }) {
  const startedAt = Date.now();

  while (Date.now() - startedAt < timeoutMs) {
    if (!isRunning()) return 'crashed';
    if (await isBooted()) return 'ready';
    await sleep(500); // asking non-stop would slow down the boot we're waiting for
  }

  return 'timeout';
}
