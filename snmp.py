"""
snmp.py - tiny SNMPv2c GET client (Python standard library only).

Used for the LIVE view: reads optic power straight from the switch instead of
waiting for LibreNMS's 5-minute poll. Read-only; it only sends GET requests.
"""
import os
import socket
import struct

# ---------------------------------------------------------------- BER encoding


def _len(n):
    if n < 0x80:
        return bytes([n])
    b = n.to_bytes((n.bit_length() + 7) // 8, "big")
    return bytes([0x80 | len(b)]) + b


def _tlv(tag, body):
    return bytes([tag]) + _len(len(body)) + body


def _int(n):
    size = max(1, (n.bit_length() + 8) // 8)
    return _tlv(0x02, n.to_bytes(size, "big", signed=True))


def _oid(oid):
    parts = [int(x) for x in oid.strip(".").split(".")]
    body = bytes([40 * parts[0] + parts[1]])
    for p in parts[2:]:
        chunk = [p & 0x7F]
        p >>= 7
        while p:
            chunk.append(0x80 | (p & 0x7F))
            p >>= 7
        body += bytes(reversed(chunk))
    return _tlv(0x06, body)


def build_get(community, request_id, oids):
    varbinds = b"".join(_tlv(0x30, _oid(o) + _tlv(0x05, b"")) for o in oids)
    pdu = _tlv(0xA0, _int(request_id) + _int(0) + _int(0) + _tlv(0x30, varbinds))
    return _tlv(0x30, _int(1) + _tlv(0x04, community.encode()) + pdu)  # version 1 = v2c


# ---------------------------------------------------------------- BER decoding

def _read_tlv(data, pos):
    tag = data[pos]
    length = data[pos + 1]
    pos += 2
    if length & 0x80:
        n = length & 0x7F
        length = int.from_bytes(data[pos:pos + n], "big")
        pos += n
    return tag, data[pos:pos + length], pos + length


def _children(body):
    out, pos = [], 0
    while pos < len(body):
        tag, val, pos = _read_tlv(body, pos)
        out.append((tag, val))
    return out


def _decode_oid(b):
    first = b[0]
    parts = [first // 40, first % 40]
    n = 0
    for x in b[1:]:
        n = (n << 7) | (x & 0x7F)
        if not x & 0x80:
            parts.append(n)
            n = 0
    return ".".join(str(p) for p in parts)


def _decode_value(tag, val):
    if tag == 0x02:                              # INTEGER (signed)
        return int.from_bytes(val, "big", signed=True) if val else 0
    if tag in (0x41, 0x42, 0x43, 0x46, 0x47):    # Counter32, Gauge32, TimeTicks, Counter64
        return int.from_bytes(val, "big")
    if tag == 0x04:
        return val
    if tag in (0x80, 0x81, 0x82):                # noSuchObject / noSuchInstance / endOfMibView
        return None
    return None


class SnmpError(Exception):
    pass


def parse_response(data, request_id):
    """Return {oid: value}. Missing/unsupported OIDs map to None."""
    tag, body, _ = _read_tlv(data, 0)
    if tag != 0x30:
        raise SnmpError("bad reply")
    items = _children(body)                      # version, community, PDU
    ptag, pbody = items[2]
    if ptag != 0xA2:
        raise SnmpError("not a response PDU")
    rid, err, _erridx, varbinds = _children(pbody)
    if _decode_value(*rid) != request_id:
        raise SnmpError("reply for another request")
    if _decode_value(*err) != 0:
        raise SnmpError(f"SNMP error status {_decode_value(*err)}")
    result = {}
    for vtag, vbody in _children(varbinds[1]):
        (_, oid_b), (vt, vv) = _children(vbody)
        result["." + _decode_oid(oid_b)] = _decode_value(vt, vv)
    return result


# ---------------------------------------------------------------- client

def get(host, community, oids, port=161, timeout=2.0, retries=1, chunk=20):
    """SNMPv2c GET for many OIDs. Returns {".1.3.6...": value-or-None}."""
    oids = ["." + o.strip(".") for o in oids]
    out = {}
    for i in range(0, len(oids), chunk):
        part = oids[i:i + chunk]
        rid = struct.unpack(">I", os.urandom(4))[0] & 0x7FFFFFFF
        packet = build_get(community, rid, part)
        last = None
        for _ in range(retries + 1):
            sock = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
            sock.settimeout(timeout)
            try:
                sock.sendto(packet, (host, port))
                while True:                      # ignore stray/late packets
                    data, _addr = sock.recvfrom(65535)
                    try:
                        out.update(parse_response(data, rid))
                        break
                    except SnmpError as e:
                        if "another request" not in str(e):
                            raise
                last = None
                break
            except socket.timeout:
                last = SnmpError(f"no answer from {host} (SNMP timeout)")
            finally:
                sock.close()
        if last:
            raise last
    return out
