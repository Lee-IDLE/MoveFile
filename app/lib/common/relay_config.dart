/// §18.3.4: relay address. Empty disables the relay entirely (LAN only).
const String kDefaultRelayUrl = '';

const String kRelayBaseUrl = String.fromEnvironment(
  'FD_RELAY_URL',
  defaultValue: kDefaultRelayUrl,
);

bool get relayEnabled => kRelayBaseUrl.isNotEmpty;
