// Port of angular/packages/service-worker/worker/src/msg.ts: messages sent
// by clients (`NgswCommChannel`) to the worker.

bool isMsgCheckForUpdates(Map<String, Object?> msg) => msg['action'] == 'CHECK_FOR_UPDATES';

bool isMsgActivateUpdate(Map<String, Object?> msg) => msg['action'] == 'ACTIVATE_UPDATE';

bool isMsgCheckVersion(Map<String, Object?> msg) => msg['action'] == 'CHECK_VERSION';
