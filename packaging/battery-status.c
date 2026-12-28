/* Source of the replacement function that install.sh writes into the battery
 * plugin (lpplug-batt 1.13), so that installing does not need a compiler.
 *
 * Many laptops report "Not charging" when plugged in with a full battery. The
 * plugin does not know that status and shows "Discharging". This version turns
 * it into "Full", which the plugin shows as "Charged, on external power".
 *
 * amd64: gcc -Os -fcf-protection=none -fno-stack-protector -c
 * arm64: clang --target=aarch64-linux-gnu -Os -c
 * install.sh adds the endbr64 / bti landing pad in front. */
int battery_is_charging(char *b) {
  char *state = *(char **)(b + 64);        /* battery.state */
  if (!state) return 1;
  if (*state == 'N') {
    *(volatile unsigned *)state = 0x6c6c7546; /* "Full" */
    ((volatile char *)state)[4] = 0;
    return 1;
  }
  return *state == 'U' || *state == 'F' || *state == 'C'
    || *(int *)(b + 24) == 0;              /* battery.current_now */
}
