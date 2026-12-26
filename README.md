# Basys 3 USB logic analyzer

1. Open DigitalLogicAnalyzer.xpr in Vivado 2018.2. Connect the board with a USB data cable, power it up, and use Hardware Manager > Open Target > Auto Connect > Program Device. Select build/analyzer.bit. Programming is volatile.
2. Open analyzer.html in desktop Chrome or Edge. Close any serial terminal using the board, click Connect USB and choose its UART port. If local file access to Web Serial is unavailable, run Python from this folder with `python -m http.server 8000 --bind 127.0.0.1` and visit http://127.0.0.1:8000/analyzer.html.
3. Select Internal counter and Capture. Look for Counter test passed. This checks 2048 bytes from the FPGA, counting 0 through 255 eight times. The initial preview is generated locally.
4. For external measurements, power down before wiring. Connect ground to JA5 or JA11 and use 3.3 V logic only. Avoid 5 V signals and the JA supply pins. Reprogram after power cycling. D0 through D7 map in order to JA1, JA2, JA3, JA4, JA7, JA8, JA9 and JA10. Unconnected channels may float.
5. Choose Immediate or a channel and edge, then Capture. Use Abort to cancel a wait. The viewer times out after 30 seconds. The center button resets the FPGA. After a board reset during capture, click Abort before retrying.

Each snapshot contains 1024 history samples, the trigger sample at index 1024 and 1023 later samples. Edges during initial history fill are ignored. Immediate uses the first sample after fill as the time origin. At 100 MS/s the window spans 20.48 us. At 0.78125 MS/s it spans 2.62144 ms. The two-stage input synchronizers introduce latency and independently sampled bits can disagree near transitions. Use several samples per pulse. The sample rate is not a guaranteed input bandwidth. Capture pauses during readout (about 0.18 s).

## Logic analyzer state diagram

The [logic_analyzer.v](DigitalLogicAnalyzer.srcs/sources_1/new/logic_analyzer.v) module uses a finite state machine (FSM). Each state represents one job. The rightmost seven-segment digit shows the current state number.

```text
                  Power up
                     |
                     v
               +-----------+
        +----->| 0  IDLE   |<-------------------------+
        |      +-----+-----+                          |
        |            | Valid capture command          |
        |            v                                |
        |      +-----------+                          |
        |      | 1  FILL   |                          |
        |      +-----+-----+                          |
        |            | 1024 samples stored            |
        |            v                                |
        |      +--------------+    No trigger yet     |
        |      | 2  WAIT_EDGE |----------------+      |
        |      |              |<---------------+      |
        |      +-----+--------+                       |
        |            | Trigger sample stored          |
        |            v                                |
        |      +-----------+                          |
        |      | 3  POST   |                          |
        |      +-----+-----+                          |
        |            | 1023 more samples stored       |
        |            v                                |
        |      +-----------+                          |
        |      | 5  DRAIN  |                          |
        |      +-----+-----+                          |
        |            | One clock cycle                |
        |            v                                |
        |      +-----------+   UART accepts last byte |
        |      | 4  DUMP   |--------------------------+
        |      +-----------+
        |
  Reset or abort from any state
```

### What each state does

The sample counts below use the default `ADDR_BITS = 11`, which gives the analyzer 2048 memory locations. Each sample stores all eight channels in one byte.

| Display | State | What happens |
| --- | --- | --- |
| 0 | `IDLE` | Waits for a capture command from the computer. A valid command sets the sample rate and trigger mode, clears the counters and memory pointer, and starts capture. |
| 1 | `FILL` | Saves the first 1024 samples. The analyzer ignores edges during this step so every capture has a full history before the trigger. |
| 2 | `WAIT_EDGE` | Keeps recording while it checks the selected channel for a rising or falling edge. When memory fills, the pointer wraps around and new samples replace the oldest ones. In immediate and counter test modes, the first sample in this state triggers the capture. |
| 3 | `POST` | Saves 1023 more samples. The trigger sample was already saved in `WAIT_EDGE`, so the total is now 1024 earlier samples + 1 trigger sample + 1023 later samples. The pointer now points to the oldest sample. |
| 5 | `DRAIN` | Gives the FPGA memory one clock cycle to put the oldest sample on the `data` output. At 100 MHz this takes just 10 ns, too briefly to see on the display. |
| 4 | `DUMP` | Sends the samples to the UART in chronological order. While `busy` is high, the analyzer waits. Each time the UART accepts a byte, the pointer advances. The analyzer returns to `IDLE` when the UART accepts byte 2048, even though the UART is still transmitting that last byte. |

**Why does 5 come before 4?** The numbers identify states. The Verilog transition logic determines their order. The first memory read must finish before the UART can accept the first byte, so `DRAIN` comes before `DUMP`.

Pressing the center reset button or sending the abort command (`0x58`) returns the analyzer to `IDLE` from any state.

## Serial protocol

Use **115200 baud, 8N1** (8 data bits, no parity, 1 stop bit) with no flow control. Send **one raw command byte** without a newline. For example, send the byte `0xAB`. Typing `AB` in a text terminal sends two ASCII bytes instead.

```text
Computer                                  FPGA
   | -------- 1 command byte -----------> |
   |                                      | Record 1024 history samples
   |                                      | Wait for edge if requested
   |                                      | Record trigger and 1023 more samples
   | <------- 2048 sample bytes --------- |
```

### Computer to FPGA

Read the diagrams from bit 7 on the left to bit 0 on the right.

```text
Bit             7   6   5   4   3   2   1   0
Edge trigger    1   r   r   r   f   c   c   c
Immediate       0   1   0   0   0   r   r   r
```

| Field | Meaning |
| --- | --- |
| `rrr` | Sample rate code from the table below |
| `f` | `0` for a rising edge (0 to 1), `1` for a falling edge (1 to 0) |
| `ccc` | Trigger channel D0 through D7. All eight channels are recorded. |

- **Edge trigger** uses `0x80 + 16*r + 8*f + c`. The FPGA ignores edges during the initial history fill, then keeps sampling until it detects the selected edge.
- **Immediate** uses `0x40 + r`. The first sample after the history fill becomes the time origin.
- **Counter test** uses `0x50` (ASCII `P`). The FPGA returns the values 0 through 255 eight times at the full capture rate.
- **Abort** uses `0x58` (ASCII `X`). Send it at any time to stop capture or transfer. A byte already in transmission can finish. Discard pending bytes before starting another capture.

### Sample rates

The interval between samples is `10 ns * 2^r`. MS/s means million samples per second.

| Rate code | Sample rate | Interval | Immediate command |
| --- | ---: | ---: | --- |
| `000` | 100 MS/s | 10 ns | `0x40` |
| `001` | 50 MS/s | 20 ns | `0x41` |
| `010` | 25 MS/s | 40 ns | `0x42` |
| `011` | 12.5 MS/s | 80 ns | `0x43` |
| `100` | 6.25 MS/s | 160 ns | `0x44` |
| `101` | 3.125 MS/s | 320 ns | `0x45` |
| `110` | 1.5625 MS/s | 640 ns | `0x46` |
| `111` | 0.78125 MS/s | 1280 ns | `0x47` |

### Command examples

| Hex | Binary | Action |
| --- | --- | --- |
| `0x40` | `01000000` | Immediate at 100 MS/s |
| `0x50` | `01010000` | Internal counter test |
| `0x58` | `01011000` | Abort |
| `0x80` | `10000000` | D0 rising at 100 MS/s |
| `0x81` | `10000001` | D1 rising at 100 MS/s |
| `0x88` | `10001000` | D0 falling at 100 MS/s |
| `0x93` | `10010011` | D3 rising at 50 MS/s |
| `0xAB` | `10101011` | D3 falling at 25 MS/s |
| `0xFF` | `11111111` | D7 falling at 0.78125 MS/s |

For example, split `0xAB` into `1 010 1 011`. The fields select edge triggering, 25 MS/s, a falling edge and channel D3.

### FPGA to computer

Each completed capture returns **2048 raw bytes**, oldest first. Each byte holds one sample of all eight channels.

```text
Bit       7    6    5    4    3    2    1    0
Channel  D7   D6   D5   D4   D3   D2   D1   D0
Pin     JA10  JA9  JA8  JA7  JA4  JA3  JA2  JA1
```

For example, a sample of `0xB2` (`10110010`) means D7, D5, D4 and D1 were high. The other channels were low.

| Sample index (zero-based) | Meaning |
| --- | --- |
| 0 through 1023 | 1024 samples before the trigger |
| 1024 | Trigger sample or immediate-mode time origin |
| 1025 through 2047 | 1023 samples after the trigger |

The FPGA sends no acknowledgement, header, timestamps, checksum or terminator. Calculate each sample's time relative to the trigger using `(index - 1024) * sample_interval`. Read all 2048 bytes before sending another capture command. Transfer takes about 178 ms, plus any time spent capturing and waiting for the trigger.

## Rebuild and test

Run from the project directory in PowerShell with Vivado installed at the default path.

```powershell
New-Item -ItemType Directory -Force build
& C:\Xilinx\Vivado\2018.2\bin\vivado.bat -mode batch -source build.tcl
.\simulate.ps1
```

The batch build reads the project and writes the bitstream and reports into build. The separate XSim testbench uses full depth for core tests and a reduced 16-byte buffer for the serial loop through top. Look for PASS analyzer in build/test.log.
