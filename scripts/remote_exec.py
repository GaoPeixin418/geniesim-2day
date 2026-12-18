#!/usr/bin/env python3
"""Minimal SSH helper for the Genie Sim cloud instance (password auth).

Usage:
  set GENIESIM_SSH_PASS=...   (env var, never hardcode)
  python remote_exec.py run "nvidia-smi"
  python remote_exec.py push local.sh /root/remote.sh
  python remote_exec.py pull /root/result.json ./result.json
  python remote_exec.py runfile scripts/init_cloud.sh check

Connection params come from env vars with sane defaults for the 9gpu instance:
  GENIESIM_SSH_HOST (default jq1.9gpu.com)
  GENIESIM_SSH_PORT (default 14170)
  GENIESIM_SSH_USER (default root)
  GENIESIM_SSH_PASS (required)
"""
import os
import sys
import time

import paramiko


def get_client():
    host = os.environ.get("GENIESIM_SSH_HOST", "jq1.9gpu.com")
    port = int(os.environ.get("GENIESIM_SSH_PORT", "14170"))
    user = os.environ.get("GENIESIM_SSH_USER", "root")
    password = os.environ.get("GENIESIM_SSH_PASS")
    if not password:
        sys.exit("GENIESIM_SSH_PASS env var is required")
    client = paramiko.SSHClient()
    client.set_missing_host_key_policy(paramiko.AutoAddPolicy())
    client.connect(host, port=port, username=user, password=password,
                   timeout=30, banner_timeout=30, auth_timeout=30)
    return client


def stream_command(client, cmd, timeout=None):
    """Run a command, streaming stdout/stderr live. Returns exit code."""
    transport = client.get_transport()
    chan = transport.open_session()
    chan.get_pty()
    chan.exec_command(cmd)
    start = time.time()
    while True:
        if chan.recv_ready():
            sys.stdout.write(chan.recv(65536).decode("utf-8", "replace"))
            sys.stdout.flush()
        if chan.recv_stderr_ready():
            sys.stderr.write(chan.recv_stderr(65536).decode("utf-8", "replace"))
            sys.stderr.flush()
        if chan.exit_status_ready() and not chan.recv_ready() and not chan.recv_stderr_ready():
            break
        if timeout and (time.time() - start) > timeout:
            chan.close()
            sys.stderr.write("\n[remote_exec] TIMEOUT after %ss\n" % timeout)
            return 124
        time.sleep(0.2)
    return chan.recv_exit_status()


def sftp_push(client, local, remote):
    sftp = client.open_sftp()
    sftp.put(local, remote)
    sftp.close()
    print("[remote_exec] uploaded %s -> %s" % (local, remote))


def sftp_pull(client, remote, local):
    os.makedirs(os.path.dirname(os.path.abspath(local)), exist_ok=True)
    sftp = client.open_sftp()
    sftp.get(remote, local)
    sftp.close()
    print("[remote_exec] downloaded %s -> %s" % (remote, local))


def main():
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    action = sys.argv[1]
    client = get_client()
    try:
        if action == "run":
            rc = stream_command(client, sys.argv[2])
        elif action == "push":
            sftp_push(client, sys.argv[2], sys.argv[3])
            rc = 0
        elif action == "pull":
            sftp_pull(client, sys.argv[2], sys.argv[3])
            rc = 0
        elif action == "runfile":
            local = sys.argv[2]
            remote = "/root/" + os.path.basename(local)
            sftp_push(client, local, remote)
            stage_args = " ".join(sys.argv[3:])
            rc = stream_command(client, "bash %s %s" % (remote, stage_args))
        else:
            sys.exit("unknown action: %s" % action)
    finally:
        client.close()
    sys.exit(rc)


if __name__ == "__main__":
    main()
