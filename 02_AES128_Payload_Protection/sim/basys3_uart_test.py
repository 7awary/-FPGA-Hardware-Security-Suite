import argparse
import os
import sys
import time
import serial
from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes


def aes128_ecb_ref(key: bytes, plaintext: bytes) -> bytes:
    cipher = Cipher(algorithms.AES(key), modes.ECB())
    encryptor = cipher.encryptor()
    return encryptor.update(plaintext) + encryptor.finalize()


def run_vector(ser: serial.Serial, name: str, key_hex: str, pt_hex: str, expected_hex: str = None) -> bool:
    key = bytes.fromhex(key_hex)
    pt = bytes.fromhex(pt_hex)
    ref_ct = aes128_ecb_ref(key, pt)

    if expected_hex is not None:
        exp_ct = bytes.fromhex(expected_hex)
        assert ref_ct == exp_ct, f"Reference mismatch on {name}"

    ser.reset_input_buffer()
    payload = key + pt  # 32 bytes: [15:0] Key (MSB first), [31:16] Plaintext (MSB first)

    t0 = time.perf_counter()
    ser.write(payload)
    ser.flush()
    rx_ct = ser.read(16)
    t1 = time.perf_counter()

    rtt_ms = (t1 - t0) * 1000.0

    if len(rx_ct) != 16:
        print(f"[FAIL] {name} | Timeout: received {len(rx_ct)}/16 bytes")
        return False

    if rx_ct == ref_ct:
        print(f"[PASS] {name} | RTT: {rtt_ms:.2f} ms | CT: {rx_ct.hex()}")
        return True
    else:
        print(f"[FAIL] {name}")
        print(f"       FPGA    : {rx_ct.hex()}")
        print(f"       Expected: {ref_ct.hex()}")
        return False


def main():
    parser = argparse.ArgumentParser(description="Basys 3 AES-128 USB-UART Verification Utility")
    parser.add_argument("--port", required=True, help="Serial COM port (e.g., COM4 or /dev/ttyUSB1)")
    parser.add_argument("--baud", type=int, default=115200, help="UART baud rate (default: 115200)")
    parser.add_argument("--random-trials", type=int, default=20, help="Number of random block trials")
    args = parser.parse_args()

    vectors = [
        (
            "NIST FIPS 197 Appendix B",
            "2b7e151628aed2a6abf7158809cf4f3c",
            "3243f6a8885a308d313198a2e0370734",
            "3925841d02dc09fbdc118597196a0b32",
        ),
        (
            "NIST FIPS 197 Appendix C.1 (Key Switch)",
            "000102030405060708090a0b0c0d0e0f",
            "00112233445566778899aabbccddeeff",
            "69c4e0d86a7b0430d8cdb78070b4c55a",
        ),
        (
            "All-Zero Key & Plaintext",
            "00000000000000000000000000000000",
            "00000000000000000000000000000000",
            "66e94bd4ef8a2c3b884cfa59ca342b2e",
        ),
    ]

    print(f"Opening {args.port} at {args.baud} baud...")
    with serial.Serial(args.port, args.baud, timeout=1.0) as ser:
        time.sleep(0.1)
        passed = 0
        total = len(vectors) + args.random_trials

        print("\n=== Known-Answer Tests (KAT) ===")
        for name, k, p, c in vectors:
            if run_vector(ser, name, k, p, c):
                passed += 1

        print(f"\n=== Random Consecutive Trials ({args.random_trials} blocks) ===")
        for i in range(args.random_trials):
            rand_key = os.urandom(16).hex()
            rand_pt = os.urandom(16).hex()
            if run_vector(ser, f"Random Trial #{i+1:02d}", rand_key, rand_pt):
                passed += 1

        print("\n==========================================")
        print(f"Summary: {passed}/{total} tests passed.")
        print("==========================================")
        sys.exit(0 if passed == total else 1)


if __name__ == "__main__":
    main()
