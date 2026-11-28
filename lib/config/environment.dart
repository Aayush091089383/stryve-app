/// The one place the backend host is configured.
///
/// The default is the **reserved** ngrok domain that fronts the FastAPI backend
/// running on this laptop. A reserved domain keeps the same hostname across
/// tunnel restarts, so one release APK reaches the server from Wi-Fi, mobile
/// data and USB tethering alike: the phone only needs internet access, never
/// the laptop's current LAN address. That is why switching networks no longer
/// needs a rebuild - nothing about the URL depends on the network.
///
/// Override it for a cloud host or a different tunnel without editing this
/// file (the value is compiled in, so a change needs a rebuild):
///
/// ```bash
/// flutter build apk --release --dart-define=BACKEND_URL=https://your-host
/// ```
///
/// Rules for the value: `https://` only, no trailing slash (every call site
/// does `'${Environment.backendUrl}$path'`). Cleartext `http://` is refused by
/// Android's release network policy on purpose, so a LAN IP is not a fallback -
/// the tunnel is what makes the app network-independent.
///
/// Never add a second copy of this URL anywhere: every request in the app reads
/// this field (see AGENTS.md, "Network").
class Environment {
  static const String backendUrl = String.fromEnvironment(
    'BACKEND_URL',
    defaultValue: 'https://bristle-displease-vertical.ngrok-free.dev',
  );
}
