class Env {
  static const ntfyBaseUrl = String.fromEnvironment(
    'NTFY_URL',
    defaultValue: 'https://ntfy.srv1456553.hstgr.cloud',
  );
  static const backendUrl = String.fromEnvironment(
    'BACKEND_URL',
    defaultValue: 'https://backend.srv1456553.hstgr.cloud',
  );
}
