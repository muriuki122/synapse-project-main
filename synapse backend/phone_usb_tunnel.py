from __future__ import annotations

import argparse
import socket
import time


class AdbError(RuntimeError):
    pass


def _receive_exact(sock: socket.socket, size: int) -> bytes:
    data = b''
    while len(data) < size:
        chunk = sock.recv(size - len(data))
        if not chunk:
            raise AdbError('ADB server closed the connection')
        data += chunk
    return data


def _send_request(sock: socket.socket, service: str) -> None:
    payload = service.encode('utf-8')
    sock.sendall(f'{len(payload):04x}'.encode('ascii') + payload)


def _read_status(sock: socket.socket, allow_failure: bool = False) -> str:
    status = _receive_exact(sock, 4)
    if status == b'OKAY':
        return ''
    if status == b'FAIL':
        length = int(_receive_exact(sock, 4), 16)
        message = _receive_exact(sock, length).decode('utf-8', 'replace')
        if allow_failure:
            return message
        raise AdbError(message)
    raise AdbError(f'Unexpected ADB response: {status!r}')


def _read_payload(sock: socket.socket) -> str:
    raw_length = sock.recv(4)
    if not raw_length:
        return ''
    length = int(raw_length, 16)
    return _receive_exact(sock, length).decode('utf-8', 'replace')


def _connect(host: str, port: int) -> socket.socket:
    return socket.create_connection((host, port), timeout=5)


def list_devices(host: str, port: int) -> list[tuple[str, str]]:
    with _connect(host, port) as sock:
        _send_request(sock, 'host:devices-l')
        _read_status(sock)
        payload = _read_payload(sock)

    devices: list[tuple[str, str]] = []
    for line in payload.splitlines():
        parts = line.split()
        if len(parts) >= 2 and parts[1] == 'device':
            devices.append((parts[0], line))
    return devices


def _open_reverse(
    host: str,
    port: int,
    serial: str,
    remote_port: int,
    local_port: int,
) -> socket.socket:
    sock = _connect(host, port)
    try:
        _send_request(sock, f'host:transport:{serial}')
        _read_status(sock)

        remote = f'tcp:{remote_port}'
        _send_request(sock, f'reverse:forward:{remote};tcp:{local_port}')
        _read_status(sock)
        return sock
    except Exception:
        sock.close()
        raise


def main() -> int:
    parser = argparse.ArgumentParser(
        description='Keep an Android USB reverse tunnel alive without adb.exe.',
    )
    parser.add_argument('--adb-host', default='127.0.0.1')
    parser.add_argument('--adb-port', type=int, default=5037)
    parser.add_argument('--serial')
    parser.add_argument('--remote-port', type=int, default=8000)
    parser.add_argument('--local-port', type=int, default=0)
    parser.add_argument('--retry-seconds', type=float, default=2.0)
    args = parser.parse_args()

    local_port = args.local_port or args.remote_port
    print('Waiting for an authorized Android device...', flush=True)

    while True:
        try:
            devices = list_devices(args.adb_host, args.adb_port)
            if args.serial:
                matching = [item for item in devices if item[0] == args.serial]
                if not matching:
                    raise AdbError(f'Device {args.serial} is not connected')
                serial = args.serial
            elif devices:
                serial = devices[0][0]
            else:
                raise AdbError('No authorized Android device is connected')

            reverse_sock = _open_reverse(
                args.adb_host,
                args.adb_port,
                serial,
                args.remote_port,
                local_port,
            )
            print(
                f'USB tunnel ready: phone 127.0.0.1:{args.remote_port} '
                f'-> PC 127.0.0.1:{local_port} ({serial})',
                flush=True,
            )

            # `reverse:forward` registers the mapping with the ADB server; the
            # command socket itself is not a data channel and can be closed
            # immediately. The mapping stays active until the device drops.
            reverse_sock.close()
            while True:
                time.sleep(args.retry_seconds)
                devices = list_devices(args.adb_host, args.adb_port)
                if not any(item[0] == serial for item in devices):
                    raise AdbError('Android device disconnected')
        except (AdbError, OSError) as error:
            print(f'Tunnel unavailable: {error}', flush=True)
            time.sleep(args.retry_seconds)


if __name__ == '__main__':
    raise SystemExit(main())
