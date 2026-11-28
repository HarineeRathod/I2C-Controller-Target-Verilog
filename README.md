# I²C Controller and Target in Verilog

FSM-based RTL for an I²C **controller** (master) and **target** (slave), with a directed Verilog testbench. Written during my final-semester B.Tech internship (January–June 2024), simulated in ModelSim-Altera and synthesised with Quartus II for a Cyclone V FPGA.

> **Status:** work in progress. The controller steps through a complete single-byte write or read, but the end of its transaction (going into STOP and back to idle) has timing bugs. The target detects START, receives the 7-bit address and sends ACK/NACK; its data-phase states are written but not yet connected. See [Known limitations](#known-limitations).

## Features

| Feature | Controller | Target |
|---|---|---|
| START and STOP generation / detection | ✅ START / ⚠️ STOP timing bug | ✅ detects START |
| 7-bit addressing + R/W bit, MSB first | ✅ sends | ✅ receives and compares with `ADDRS` |
| ACK/NACK after address | ✅ samples, flags `ack_error` on NACK | ✅ drives ACK on match, NACK otherwise |
| Single-byte write | ✅ sends `data_in`, checks ACK | ⚠️ `Read_data` state written, not reached |
| Single-byte read | ✅ shifts into `data_out`, ends with NACK | ⚠️ `Send_data` state written, not reached |
| SCL generation | ✅ 100 kHz (standard mode) from 40 MHz | — (follows the bus) |

## How it works

### Bit timing

Both modules run on a 40 MHz system clock. One SCL bit period is 40 MHz / 100 kHz = **400 clock cycles**. A counter splits it into four 100-cycle phases (`pulse` = 0 to 3):

```
            pulse 0     pulse 1     pulse 2     pulse 3
counter     0..99       100..199    200..299    300..399
SCL         low         low         high        high
SDA         ----------- changes --- stable ------------
                                    ^ sampled at counter = 200
```

- Data is put on SDA in pulse 1, while SCL is low.
- SCL rises at pulse 2 and the receiver samples SDA there, so SDA is stable while SCL is high.
- **START:** SDA falls while SCL is high (pulse 2 of the `Start` state).
- **STOP:** SDA rises while SCL is high (pulse 2 of the `Stop` state).

The target has its own copy of the counter. While the bus is idle, it holds its counter at 202 (pulse 2), so when it detects START it starts counting in step with the controller.

### Controller FSM (`rtl/i2c_controller.v`)

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Start: new_data = 1
    Start --> Write_addr
    Write_addr --> Ack_1: 7-bit addr + R/W sent
    Ack_1 --> Write_data: ACK and R/W = 0
    Ack_1 --> Read_data: ACK and R/W = 1
    Ack_1 --> Stop: NACK (ack_error = 1)
    Write_data --> Ack_2: 8 bits sent
    Ack_2 --> Stop: ack_error = 1 on NACK
    Read_data --> Controller_ack: 8 bits received
    Controller_ack --> Stop: controller sends NACK
    Stop --> Idle: done = 1
```

`new_data` latches `{addr, rw}` and `data_in` and starts a transaction. `bus_busy` is high from START to STOP, and `done` pulses for one clock when STOP completes.

### Target FSM (`rtl/i2c_target.v`)

```mermaid
stateDiagram-v2
    [*] --> Idle
    Idle --> Wait_pulse: SCL = 1 and SDA = 0 (START)
    Wait_pulse --> Read_addr: end of START bit
    Read_addr --> Ack1_send: 8 bits received
    Ack1_send --> Ack1_send: ACK if addr = ADDRS, else NACK
    note right of Ack1_send
        Read_data, Ack2_send, Send_data,
        Controller_ack and Detect_stop
        are written but not yet reached
    end note
```

The target's address is set by the parameter `ADDRS` (default `7'b1101101`).

## Interface

**`i2c_controller`**

| Port | Dir | Width | Description |
|---|---|---|---|
| `clk` | in | 1 | 40 MHz system clock |
| `rst` | in | 1 | Synchronous reset, active high |
| `new_data` | in | 1 | Start a transaction |
| `addr` | in | 7 | Target address |
| `rw` | in | 1 | 0 = write, 1 = read |
| `data_in` | in | 8 | Byte to write |
| `data_out` | out | 8 | Byte read |
| `sda_in` | inout | 1 | Serial data |
| `scl_in` | inout | 1 | Serial clock (driven by the controller) |
| `bus_busy` | out | 1 | High from START to STOP |
| `ack_error` | out | 1 | Target sent NACK |
| `done` | out | 1 | One-clock pulse when the transaction ends |

**`i2c_target`**: `clk`, `rst`, `scl` (in), `sda` (inout), `ack_error`, `done` (out). Parameters: `ADDRS`, `system_freq`, `i2c_freq`.

## Repository layout

```
rtl/i2c_controller.v      controller (master)
rtl/i2c_target.v          target (slave)
tb/tb.v                   testbench (controller + target on one bus)
sim/modelsim/run.do       ModelSim / Questa script
quartus/                  Quartus II 14.0 project (Cyclone V)
docs/                     synthesis summary
```

## Simulation

The testbench connects the controller and target on one SDA/SCL bus and selects a test with `+testname=<name>`:

| Test | What it does |
|---|---|
| `data_sanity` (default) | Reset, then write `8'b10010001` to address `7'b1101101` |
| `reset` | Start a write with a random byte (1 to 9), then assert reset 25 µs later, mid-transaction |

Run with ModelSim or Questa:

```
cd sim/modelsim
vsim -do run.do
```

The simulation stops at 500 µs. `new_data` stays high, so the controller starts a new transaction after each STOP (about 200 µs per single-byte write).

<!-- Add a waveform screenshot here: docs/waveform_write.png -->

## Synthesis

Analysis & Synthesis in Quartus II 14.0 Web Edition, Cyclone V `5CGXFC7C7F23C8`, top level `i2c_controller`: **0 errors, 80 registers, 32 pins**. Full summary: [`docs/quartus_synthesis_summary.txt`](docs/quartus_synthesis_summary.txt).

## Known limitations

1. **Controller: SCL never goes low between the last ACK/NACK bit and STOP.** `Ack_1`, `Ack_2` and `Controller_ack` end with SCL high, and `Stop` keeps it high. The 9th clock pulse therefore never finishes. When SDA was high in that bit (a NACK, or the controller's NACK after a read), the controller then pulls SDA low while SCL is high, which the bus sees as an extra START just before the STOP.
2. **Controller: SCL left low after STOP.** At the end of `Stop`, SCL is driven low and stays low in `Idle`. An idle I²C bus should have both SCL and SDA high.
3. **Target data phase not connected.** After the address ACK, the target stays in `Ack1_send`: the transition to the next state is commented out and the R/W bit (`r_addr[0]`) is not used. Because of this, the target keeps driving SDA low in later bit periods. In the write test, the controller's data-byte ACK therefore comes from that leftover drive, not from a real acknowledgment, and bits that are 1 clash on the bus.
4. **Read path not tested end-to-end.** The target has no data register or memory to return (`data_out` is never loaded), and the testbench only runs a write.
5. **Push-pull instead of open-drain.** Both modules drive SDA high and low. Real I²C is open-drain: devices only pull low and a pull-up resistor provides the high level. The testbench has no pull-up.
6. **Single byte per transaction.** No repeated START, clock stretching, multi-controller arbitration or 10-bit addressing.
7. **Target timing comes from its own counter, not from SCL.** It only stays in step because both modules share one clock in simulation. A real target should detect SCL edges, after synchronising SCL and SDA with two flip-flops.
8. **Testbench.** Directed tests, no self-checking. `ack_error` and `done` from both modules drive the same testbench wires, so they show X when the two disagree.
9. **Coding style.** Some clocked blocks mix blocking (`=`) and non-blocking (`<=`) assignments.

## Next steps

- Pull SCL low at the end of each ACK bit, add an SCL-low phase at the start of `Stop`, and leave SCL high in `Idle`.
- Store the R/W bit in the target and connect `Ack1_send` to `Read_data` / `Send_data`; add a small register file.
- Switch to open-drain outputs (`assign sda = drive_low ? 1'b0 : 1'bz;`) with `pullup` in the testbench.
- Make the testbench self-checking: write a byte, read it back, compare, and test a wrong address for NACK.
- Add multi-byte transfers and repeated START.
