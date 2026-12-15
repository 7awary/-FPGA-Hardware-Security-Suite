# AES-128 Hardware Core & Host Interface Specification (Student 2)

## 1. Overview & Coordination Scope
This document specifies the RTL block interface, timing behavior, byte ordering, and host transport framing for the **Basys 3 (Artix-7 `xc7a35tcpg236-1`)** AES-128 accelerator (`02_AES128_Payload_Protection`), coordinated with **Student 4** for protected payload transfer.

* **Standard Compliance:** NIST FIPS 197 (AES-128 Encryption Primitive).
* **Architecture:** Iterative 128-bit datapath with on-the-fly key expansion (11 clock cycles per block).
* **Target Clock:** 100 MHz (`10.0 ns` period) on Basys 3.

---

## 2. RTL Core Interface (`aes128_core`)

| Signal | Direction | Width | Polarity / Timing | Description |
| :--- | :---: | :---: | :--- | :--- |
| `clk` | Input | 1-bit | Rising-edge | System clock (`100 MHz`). |
| `rst_n` | Input | 1-bit | Active-Low, Sync | Resets FSM, registers, and error/done flags. |
| `key_in` | Input | 128-bit | Sampled on `start` | 128-bit AES cipher key (Big-Endian). |
| `block_in` | Input | 128-bit | Sampled on `start` | 128-bit plaintext input block (Big-Endian). |
| `start` | Input | 1-bit | Active-High pulse | Initiates encryption when `busy == 0` (or on `done` cycle). |
| `block_out` | Output | 128-bit | Valid when `done == 1` | 128-bit ciphertext output block (Big-Endian). |
| `done` | Output | 1-bit | 1-cycle pulse | Asserted on Cycle 10 (11th clock edge) when `block_out` is valid. |
| `busy` | Output | 1-bit | Level | High from Cycle 0 (`start`) until `done` is asserted. |
| `err` | Output | 1-bit | 1-cycle pulse | Asserted if `start` is pulsed while `busy == 1` (except on `done` cycle). |

### Handshake & Timing Rules
* **Latency:** Fixed **11 clock cycles** from `start` assertion (`S_IDLE` -> `S_BUSY` rounds 1..9 -> `S_LAST_ROUND` round 10).
* **Initiation Interval (II):** **11 clock cycles** (supports zero-bubble back-to-back streaming if `start` is asserted on the `done` cycle).
* **Key Isolation:** `key_in` and `block_in` are latched internally at `start`; changes on external input buses mid-operation do not corrupt the active block.
* **Error Handling:** Spurious `start` pulses during `S_BUSY` trigger a 1-cycle `err` pulse without aborting the in-progress encryption.

---

## 3. Byte Ordering (Endianness)
All multi-byte fields follow **Network Byte Order (Big-Endian)** matching NIST FIPS 197 Appendix B:
* **Byte 0 (First transmitted / MSB):** `bus[127:120]`
* **Byte 15 (Last transmitted / LSB):** `bus[7:0]`
* Example: Key `2b7e1516...09cf4f3c` maps `0x2b` to `key_in[127:120]` and `0x3c` to `key_in[7:0]`.

---

## 4. Host-to-FPGA Transport Framing (Term 1 USB-UART Bring-Up)
For standalone board validation via `aes128_basys3_top` over Basys 3 USB-UART (**115200 baud, 8N1**):

1. **Host -> FPGA Request Frame (32 Bytes Total):**
   * **Bytes `0..15`:** 128-bit `key_in` (MSB first).
   * **Bytes `16..31`:** 128-bit `block_in` (MSB first).
2. **FPGA Execution:**
   * Upon receiving byte 31, the wrapper pulses `start` for 1 cycle and waits for `done`.
3. **FPGA -> Host Response Frame (16 Bytes Total):**
   * **Bytes `0..15`:** 128-bit `block_out` ciphertext (MSB first).

---

## 5. Status LED Mapping on Basys 3
* **`LED[0]` (`U16`):** `aes_busy` (Core actively processing).
* **`LED[1]` (`E19`):** `done_latched` (Set after block completion; cleared on next block start).
* **`LED[2]` (`U19`):** `err_latched` (Sticky protocol error indicator; cleared on `btnC` reset).
* **`LED[3]` (`V19`):** Ready indicator (`ctrl_state == ST_RECV`).

---

## 6. Planned Term 2 Extension Boundary (AES-GCM Packet Engine)
In Term 2, `aes128_core` remains unchanged as the underlying block cipher primitive inside the **AES-GCM Packet Engine** (NIST SP 800-38D):
* **Counter Mode (CTR):** Drives `block_in` with `J0 || inc32(counter)` while `key_in` holds the session key.
* **Authentication (GHASH):** Computes authentication tag over AAD and ciphertext; received plaintext is buffered and released to the host **only after tag verification succeeds**.