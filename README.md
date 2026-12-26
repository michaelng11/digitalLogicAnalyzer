# Basys 3 USB logic analyzer

Capture **8 digital signals** on Pmod JA, view the waveforms in a browser, and export samples to CSV. Each capture holds **2,048 samples** at up to **100 million samples per second**.

[Quick start](#quick-start) · [External signals](#capture-external-signals) · [Troubleshooting](#troubleshooting) · [State diagram](#state-diagram) · [UART protocol](#serial-protocol) · [Build and test](#rebuild-and-test)

## Quick start

You can test the FPGA and USB connection without connecting any probes. You'll need a Basys 3 board, a USB data cable, Vivado 2018.2 and desktop Chrome or Edge.

### 1. Program the board

1. Connect the board to your computer with the USB cable and switch it on.
2. Open [DigitalLogicAnalyzer.xpr](DigitalLogicAnalyzer.xpr) in Vivado.
3. If you don't have `build/analyzer.bit`, [build the bitstream](#build-the-bitstream) first.
4. Open **Hardware Manager → Open Target → Auto Connect**.
5. Select **Program Device**, choose `build/analyzer.bit` and click **Program**.

The FPGA loses this configuration when you switch off the board. Repeat the programming step after each power cycle.

### 2. Connect the waveform viewer

1. Close any serial terminal using the board's UART port.
2. Open [analyzer.html](analyzer.html) from your local project folder in Chrome or Edge.
3. Click **Connect USB** and choose the board's UART port.

The initial waveform is a simulated preview. Run the counter test to check that data is coming from the FPGA.

### 3. Run the counter test

1. Under **Trigger**, select **Internal counter**.
2. Click **Capture**.
3. Look for **Counter test passed**. This confirms that the viewer received the expected sequence of bytes from 0 through 255, repeated eight times.

## Capture external signals

### Wire the JA connector

**Switch off the board before wiring. Use 3.3 V logic only.** Connect the signal source's ground to JA5 or JA11. Keep 5 V signals and the JA power pins away from the inputs.

| Viewer channel | D0 | D1 | D2 | D3 | D4 | D5 | D6 | D7 |
| --- | --- | --- | --- | --- | --- | --- | --- | --- |
| Pmod pin | JA1 | JA2 | JA3 | JA4 | JA7 | JA8 | JA9 | JA10 |

Power the board back on, program it again and reconnect the viewer. Unconnected channels can show random transitions.

### Choose a trigger

| Trigger | When to use it |
| --- | --- |
| **Immediate** | Check the inputs without waiting for a transition. |
| **Rising edge** | Capture the moment the selected channel changes from 0 to 1. |
| **Falling edge** | Capture the moment the selected channel changes from 1 to 0. |

Select a **Sample rate** and **Trigger**. For an edge trigger, select the **Channel** to watch. Click **Capture**. All eight channels are recorded together.

For example, to capture a pulse on JA1, select **Rising edge** and **D0 / JA1**. Click **Capture**, then generate the pulse once the board displays **2**.

### Read and save the waveform

- The **orange line** marks sample 1,024. This is the trigger point, or the time origin for an immediate capture.
- Use **Zoom** and **Position** to inspect a smaller time window. Move the pointer over the trace to see the sample number, time and byte value.
- Click **Export CSV** to save the complete capture, including the time in nanoseconds and all eight channel values.

### Choose a time window

Faster sampling shows more detail. Slower sampling covers more time using the same memory.

| Sample rate | Time between samples | Capture window |
| --- | ---: | ---: |
| 100 MS/s | 10 ns | 20.48 µs |
| 25 MS/s | 40 ns | 81.92 µs |
| 0.78125 MS/s | 1,280 ns | 2.62144 ms |

Aim for several samples per pulse. Short pulses can be missed. Each input passes through two flip-flops, so transitions on different channels can appear one sample apart even when they occur together. Sampling pauses for about 0.18 seconds while the FPGA sends the capture.

## Troubleshooting

| Symptom | What to try |
| --- | --- |
| The viewer shows only a preview | Open it in desktop Chrome or Edge. If local file access is blocked, use the local server below. |
| The port is unavailable | Close other serial terminals and check that the USB cable carries data. |
| The display stays on **2** | The FPGA is waiting for an edge. Check the channel and polarity, or click **Abort** and try **Immediate**. The viewer times out after 30 seconds. |
| You reset the board during a capture | Click **Abort** in the viewer before trying again. |

### Run the viewer on localhost

If needed, run this command from the project folder with Python installed, then open [the local viewer](http://127.0.0.1:8000/analyzer.html).

```powershell
python -m http.server 8000 --bind 127.0.0.1
```

## State diagram

The finite state machine (FSM) in [logic_analyzer.v](DigitalLogicAnalyzer.srcs/sources_1/new/logic_analyzer.v) controls one capture at a time. Start at **IDLE** and follow the arrows clockwise. Each circle's number matches the rightmost digit on the board.

![Six circular states in capture order. IDLE leads to FILL, WAIT_EDGE, POST, DRAIN, DUMP and back to IDLE.](docs/logic-analyzer-fsm.svg)

### What each state does

| Display | State | What happens |
| --- | --- | --- |
| 0 | `IDLE` | Waits for a command, then sets the capture options and clears the counters and memory pointer. |
| 1 | `FILL` | Records 1,024 samples of history. Edges during this initial fill are ignored. |
| 2 | `WAIT_EDGE` | Keeps sampling until the chosen edge occurs. Once memory fills, new samples replace the oldest ones. Immediate and counter modes trigger on the first sample in this state. |
| 3 | `POST` | Records 1,023 more samples. The trigger sample is already in memory, bringing the total to 2,048. |
| 5 | `DRAIN` | Waits one clock cycle (10 ns) for memory to put the oldest sample on the data output. |
| 4 | `DUMP` | Sends samples oldest first, waiting while the UART is busy. Returns to `IDLE` when the UART accepts the last byte. |

**Why does 5 come before 4?** The numbers identify states. The FPGA needs to read the first byte from memory before it can start sending data.

Press the center button or send `0x58` to return to `IDLE` from any state.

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

Run these commands in PowerShell from the project folder. The paths assume Vivado 2018.2 is installed in the default location.

### Build the bitstream

```powershell
New-Item -ItemType Directory -Force build
& C:\Xilinx\Vivado\2018.2\bin\vivado.bat -mode batch -source build.tcl
```

[build.tcl](build.tcl) writes the programming file to `build/analyzer.bit`. Check `build/timing.rpt` and `build/utilization.rpt` for timing and resource use.

### Run the XSim tests

```powershell
.\simulate.ps1
```

Look for **PASS analyzer** in `build/test.log`. The [testbench](analyzer_tb.v) uses the full 2,048 samples for core tests and a smaller 16-byte buffer to test the UART through `top`.
