// SPDX-License-Identifier: GPL-2.0-or-later
//
// rpi5-pio: the radio core (rtl/core/rbv_core.sv, six receivers) with this
// project's control and AD9866 start-up (as rpi4-i2s) and the RP1 PIO
// transport of the Raspberry Pi 5 driver (driver/kernel/rb_pio.h). TX = 0
// builds the receive image: nothing on the transmit side is wired. TX = 1
// builds the transmit image.
//
// Clock domains:
//   cfg    the board clock as it arrives on pin 53 (38.4 MHz, then 76.8 MHz
//          once the AD9866 is programmed): control registers, AD9866
//          start-up and register upkeep. Needs no PLL.
//   radio  PLL 76.8 MHz and 153.6 MHz: radio core, AD9866 buses, PA lines;
//          the receive bus's input registers on the 153.6 MHz shifted about
//          102 ps later (same PLL, timed as one domain).
//   pi_rx  the Pi's RX clock: the receive FIFO's read side and the RX wire
//          (rbv_pio_rx). It stops whenever the Pi stops its state machine.
//   pi_tx  the Pi's TX clock: the TX wire and the transmit FIFO's write
//          side (rbv_pio_tx). It runs only while the Pi sends.
//   spi    the Pi's SPI clock: frame shifting only.
// Nothing in the two Pi clock domains is reset or cleared: their FIFOs are
// never cleared, so a Pi clock may stop and start at any edge.
//
// Transmit (TX = 1). Every one of these must hold for the radio core to
// transmit from the host's samples: CONTROL run, KEYING PTT and KEYING
// permission, the last written within KEY_WD_CYCLES (about a second;
// otherwise KEYING clears itself). The PA lines additionally need CONTROL
// PA allowed and loopback clear; envpa and envbias also need PA enable
// (TX_CONFIG bit 8), and inttr needs PA enable or T/R disable clear (bit
// 9). The CW key and PTT on the PA board's jack key the radio core only
// with run and the transmit permission set, so the keying watchdog stops
// them too. The AD9866's transmit gain is TX_CONFIG's drive while
// transmitting or keyed, and its lowest otherwise; TX quiet is high only
// while the core transmits.
// Loopback: the AD9866's digital loopback, the TxDAC and IAMP powered down
// (register 0x01), every PA line held low; TX quiet still follows the core,
// since held low it stops the AD9866 taking TX words; transmit samples come
// back on the receive bus.
//
// Board registers (space 1):
//   00 ID        ro  0x52425633 ("RBV3")
//   01 VERSION   ro  major in 31..16, minor in 15..0
//   02 CAPS      ro  3..0 receivers, 4 transmit available, 11..8 transport
//                    (2 = RP1 PIO), 15..12 FPGA (1 = 10CL016, 2 = 10CL025)
//   03 STATUS    rw  0 PLL locked, 1 AD9866 set up, 2 radio running,
//                    3 link enabled (always 1: the Pi drives the clocks),
//                    4 receive FIFO was full, 5 ADC hit full scale, 6 a
//                    frame had a bad CRC; write 1s to clear 4..6
//   04 CONTROL   rw  0 run, 1 restart (self-clearing: AD9866 start-up and
//                    radio reset), 2 PA allowed, 3 loopback
//   05 KEYING    rw  0 PTT, 1 transmit permission
//   06 LINK      ro  0 (the Pi's state machines set the link's pace)
//   07 CRC_ERR   ro  frames with a bad CRC
//   08 FRAMES    ro  frames accepted
//   09 FIFO_FULL ro  times the receive FIFO refused a frame
//   0A LINK_TX   ro  values sent to the Pi
//   0B LINK_RX   ro  transmit samples received from the Pi
//   0C AD_READ   rw  write 4..0 = AD9866 register to read; reads
//                    31 busy, 7..0 value
//   0D SCRATCH   rw
//   0E AD_WRITES ro  AD9866 register writes made
//   0F SEQ_GAPS  ro  0 (the PIO wire has no sequence numbers)
//   10 TX_OVF    ro  transmit samples dropped: the FIFO was full
//   11 TX_UNDER  ro  radio clocks the core wanted a sample while transmitting
//                    and the FIFO was empty
//   12 STATUS2   rw  as reply byte 6; write 1s to clear 4 (3 holds since
//                    the image was loaded)
//   13 TX_BAD    ro  0
//   14 REALIGNS  ro  0
// Counters in the Pi clock domains (0A, 0B, 10) are read without a
// handshake: exact while that clock is still, approximate while it runs.
// Status 2 (reply byte 6): 0 the core's CW or jack PTT, 1 jack CW key,
//   2 jack PTT, 3 transmit FIFO overflowed, 4 keying watchdog cleared
//   KEYING, 5 the core is transmitting, 6 0, 7 loopback.
//   20..33       the radio's registers: rw, a read returns the last value
//                written. 20 RX_CONFIG, 21 TX_PHASE, 22.. RX_PHASE, 32
//                TX_TIMING, 33 CW_HANG go to the radio core
//                (rtl/core/rbv_core.sv); 30 LNA (5..0 the AD9866 receive
//                gain code) and 31 TX_CONFIG (7..0 drive, 8 PA enable, 9
//                T/R disable) are this module's.
// Radio space (space 0) is not used: writes are ignored, reads return 0.
module rbv_rpi5_top #(
    parameter bit TX = 1'b0,
    parameter int NR = 6,
    parameter int FPGA = 2,                   // CAPS 15..12: 1 = 10CL016, 2 = 10CL025
    parameter int FIR_MAX_DEPTH = 0,          // 256: receive filter memories split by depth
    parameter int RESET_CYCLES = 4096,
    parameter int LOCK_CYCLES  = 131072,
    parameter int KEY_WD_CYCLES = 76800000,   // about a second at 76.8 MHz
    parameter int MS_CYCLES = 76800
) (
    input  logic       clk53,

    input  logic       spi_sck,
    input  logic       spi_ce0_n,
    input  logic       spi_mosi,
    output logic       spi_miso,

    input  logic       pi_rx_clk,     // GPIO 6
    output logic [3:0] pi_rx_data,    // GPIO 18..21
    output logic       pi_rx_ready,   // GPIO 25
    input  logic       pi_tx_clk,     // GPIO 4
    input  logic       pi_tx_data,    // GPIO 5
    output logic       pi_tx_ready,   // GPIO 12

    input  logic       jack_tip,      // CW key, active low
    input  logic       jack_ring,     // PTT, active low
    output logic [3:0] pa_out,        // exttr, inttr, envpa, envbias

    output logic       ad_rst_n,
    output logic       ad_mode,
    output logic       ad_sen_n,
    output logic       ad_sclk,
    inout  wire        ad_sdio,
    input  logic [5:0] ad_rx,
    input  logic       ad_rxsync,
    output logic [5:0] ad_tx,
    output logic       ad_txsync,
    output logic       ad_txquiet_n
);

    localparam logic [31:0] ID      = 32'h52425633;
    localparam logic [31:0] VERSION = 32'h0001_0000;
    localparam logic [3:0]  NR4     = NR;
    localparam logic        TX1     = TX;
    localparam logic [3:0]  FPGA4   = FPGA;
    localparam logic [31:0] CAPS    = {16'd0, FPGA4, 4'd2, 3'd0, TX1, NR4};

    assign ad_mode = 1'b1;

    // ---- clocks ----
    logic clk, clk_2x, clk_rxcap, pll_locked;
    rbt_pll #(.C3_PHASE_PS("102")) pll_i (
        .inclk0(clk53), .c0(clk), .c1(clk_2x), .c2(), .c3(clk_rxcap),
        .locked(pll_locked));

    // ======================= cfg domain (clk53) =======================
    logic        rd_req, rd_space, frame_stb, frame_bad, f_write, f_space;
    logic [5:0]  rd_addr, f_addr;
    logic [31:0] f_data, rd_data;
    logic [7:0]  status_byte, status2_byte;

    rbv_spi spi_i (
        .sck(spi_sck), .cs_n(spi_ce0_n), .mosi(spi_mosi), .miso(spi_miso),
        .clk(clk53), .rd_req(rd_req), .rd_space(rd_space), .rd_addr(rd_addr),
        .rd_data(rd_data), .status(status_byte), .status2(status2_byte),
        .frame_stb(frame_stb), .frame_bad(frame_bad), .f_write(f_write), .f_space(f_space),
        .f_addr(f_addr), .f_data(f_data)
    );

    logic [31:0] shadow [0:63];
    logic [31:0] shadow_q;
    logic [31:0] control = 32'd0, scratch = 32'd0;
    logic [1:0]  keying = 2'b00;
    logic [31:0] crc_err = 32'd0, frames = 32'd0;
    logic [2:0]  sticky = 3'd0;
    logic [1:0]  sticky2 = 2'd0;        // tx FIFO overflow, keying watchdog
    logic        restart = 1'b1;
    logic        gain_req = 1'b0, adrd_req = 1'b0;
    logic [5:0]  gain_code = 6'd0;
    logic [4:0]  adrd_addr = 5'd0;
    logic [7:0]  ad_value;
    logic        ad_busy, setup_done;
    logic [15:0] ad_writes;
    logic        sdio_out, sdio_oe;
    logic [7:0]  drive = 8'd0;          // command 0x09 bits 31..24
    logic [26:0] key_age = 27'd0;

    // Radio command handshake to the radio domain.
    logic        cmd_tgl = 1'b0;
    logic [5:0]  cmd_addr_c = 6'd0;
    logic [31:0] cmd_data_c = 32'd0;

    // Status from the other domains.
    logic [1:0]  lock_c = 2'b00, run_ok_c = 2'b00, full_c = 2'b00, ovl_c = 2'b00;
    logic [1:0]  txon_c = 2'b00, cwp_c = 2'b00, ovf_c = 2'b00;
    logic        radio_running, fifo_full_r, adc_ovl_r;
    logic [31:0] full_count_c = 32'd0;
    logic        full_prev = 1'b0;
    logic [31:0] link_tx_words, link_rx_words, tx_ovf_count, tx_under_count;
    logic        tx_on, cw_on;
    logic        jack_key = 1'b0, jack_ptt = 1'b0;
    logic        ovf_flag_l;

    always_ff @(posedge clk53) begin
        lock_c   <= {lock_c[0], pll_locked};
        run_ok_c <= {run_ok_c[0], radio_running};
        full_c   <= {full_c[0], fifo_full_r};
        ovl_c    <= {ovl_c[0], adc_ovl_r};
        txon_c   <= {txon_c[0], tx_on};
        cwp_c    <= {cwp_c[0], cw_on | jack_ptt};
        ovf_c    <= {ovf_c[0], ovf_flag_l};
        full_prev <= full_c[1];
        if (full_c[1] && !full_prev) begin
            sticky[0]    <= 1'b1;
            full_count_c <= full_count_c + 32'd1;
        end
        if (ovl_c[1]) sticky[1] <= 1'b1;
        if (ovf_c[1]) sticky2[0] <= 1'b1;

        restart  <= 1'b0;
        gain_req <= 1'b0;
        adrd_req <= 1'b0;

        // Keying watchdog: KEYING clears itself unless rewritten in time.
        if (keying != 2'b00) begin
            if (key_age == KEY_WD_CYCLES[26:0]) begin
                keying     <= 2'b00;
                sticky2[1] <= 1'b1;
            end else key_age <= key_age + 27'd1;
        end

        if (frame_bad) begin
            crc_err   <= crc_err + 32'd1;
            sticky[2] <= 1'b1;
        end
        if (frame_stb) begin
            frames <= frames + 32'd1;
            if (f_write && f_space && f_addr[5]) begin
                // The radio's registers: kept for reading back, and passed
                // to the radio domain.
                shadow[f_addr] <= f_data;
                cmd_addr_c <= f_addr;
                cmd_data_c <= f_data;
                cmd_tgl    <= ~cmd_tgl;
                if (f_addr == 6'h30) begin
                    gain_code <= f_data[5:0];
                    gain_req  <= 1'b1;
                end
                if (f_addr == 6'h31) drive <= f_data[7:0];
            end else if (f_write && f_space) begin
                case (f_addr)
                    6'h03: sticky <= sticky & ~f_data[6:4];
                    6'h04: begin
                        control <= {28'd0, f_data[3:2], 1'b0, f_data[0]};
                        if (f_data[1]) restart <= 1'b1;
                    end
                    6'h05: begin
                        keying  <= TX ? f_data[1:0] : 2'b00;
                        key_age <= 27'd0;
                    end
                    6'h0C: begin
                        adrd_addr <= f_data[4:0];
                        adrd_req  <= 1'b1;
                    end
                    6'h0D: scratch <= f_data;
                    6'h12: sticky2 <= sticky2 & ~{f_data[4], f_data[3]};
                    default: ;
                endcase
            end
        end
        if (restart) keying <= 2'b00;
    end

    assign status_byte  = {1'b0, sticky[2], sticky[1], sticky[0], 1'b1,
                           run_ok_c[1], setup_done, lock_c[1]};
    assign status2_byte = {control[3], 1'b0, txon_c[1], sticky2[1], sticky2[0],
                           jack_ptt, jack_key, cwp_c[1]};

    // Register reads: address registered, then the shadow RAM and the mux.
    logic        rsp_q = 1'b0;
    logic [5:0]  rad_q = 6'd0;
    always_ff @(posedge clk53) begin
        rsp_q    <= rd_space;
        rad_q    <= rd_addr;
        shadow_q <= shadow[rd_addr];
        if (!rsp_q) rd_data <= 32'd0;
        else if (rad_q[5]) rd_data <= shadow_q;
        else case (rad_q)
            6'h00: rd_data <= ID;
            6'h01: rd_data <= VERSION;
            6'h02: rd_data <= CAPS;
            6'h03: rd_data <= {25'd0, sticky, 1'b1, run_ok_c[1], setup_done, lock_c[1]};
            6'h04: rd_data <= control;
            6'h05: rd_data <= {30'd0, keying};
            6'h06: rd_data <= 32'd0;
            6'h07: rd_data <= crc_err;
            6'h08: rd_data <= frames;
            6'h09: rd_data <= full_count_c;
            6'h0A: rd_data <= link_tx_words;
            6'h0B: rd_data <= link_rx_words;
            6'h0C: rd_data <= {ad_busy, 23'd0, ad_value};
            6'h0D: rd_data <= scratch;
            6'h0E: rd_data <= {16'd0, ad_writes};
            6'h0F: rd_data <= 32'd0;
            6'h10: rd_data <= tx_ovf_count;
            6'h11: rd_data <= tx_under_count;
            6'h12: rd_data <= {24'd0, status2_byte};
            6'h13: rd_data <= 32'd0;
            6'h14: rd_data <= 32'd0;
            default: rd_data <= 32'hDEADBEEF;
        endcase
    end

    // Transmit gain: the drive while keyed or transmitting, else the lowest.
    // Drive byte d to code 0..39 as the Hermes-Lite 2 gateware maps it.
    logic [5:0] drive_code, tx_code;
    logic [8:0] drive9, code9;
    assign drive9     = {1'b0, drive};
    assign code9      = ((drive9 + 9'd4) >> 3) + (drive9 >> 5);
    assign drive_code = code9[5:0];
    assign tx_code    = (TX && !control[3] && ((keying == 2'b11) || txon_c[1])) ? drive_code : 6'd0;

    // AD9866 power: the receive path while run is set; the transmit path
    // while transmitting is wanted (tx_power, from the radio domain). The
    // core is keyed only once the TxDAC has settled (dac_ready), or in
    // loopback, where the TxDAC stays off.
    logic tx_power, dac_ready;
    rbv_adseq #(.TX(TX), .RESET_CYCLES(RESET_CYCLES), .LOCK_CYCLES(LOCK_CYCLES)) adseq_i (
        .clk(clk53), .restart(restart), .pll_locked(pll_locked),
        .rx_on(control[0]), .tx_power(tx_power), .loopback(control[3]), .dac_ready(dac_ready),
        .tx_code(tx_code),
        .gain_req(gain_req), .gain_code(gain_code),
        .rd_req(adrd_req), .rd_addr(adrd_addr), .rd_value(ad_value), .rd_busy(ad_busy),
        .done(setup_done), .writes(ad_writes),
        .ad_rst_n(ad_rst_n), .ad_sen_n(ad_sen_n), .ad_sclk(ad_sclk),
        .ad_sdio_out(sdio_out), .ad_sdio_oe(sdio_oe), .ad_sdio_in(ad_sdio)
    );
    assign ad_sdio = sdio_oe ? sdio_out : 1'bz;

    // Jack inputs (pull-ups, active low), debounced on a millisecond tick:
    // a level is taken once it has held for 6 ms.
    localparam logic [16:0] MS_LAST = MS_CYCLES - 1;
    logic [16:0] ms_div = 17'd0;
    logic        ms_tick;
    always_ff @(posedge clk53) ms_div <= (ms_div == MS_LAST) ? 17'd0 : ms_div + 17'd1;
    assign ms_tick = (ms_div == 17'd0);
    logic [1:0] tip_s = 2'b11, ring_s = 2'b11;
    logic [5:0] tip_h = 6'h3F, ring_h = 6'h3F;
    always_ff @(posedge clk53) begin
        tip_s  <= {tip_s[0], jack_tip};
        ring_s <= {ring_s[0], jack_ring};
        if (ms_tick) begin
            tip_h  <= {tip_h[4:0], tip_s[1]};
            ring_h <= {ring_h[4:0], ring_s[1]};
            if (tip_h == 6'h00) jack_key <= 1'b1;
            else if (tip_h == 6'h3F) jack_key <= 1'b0;
            if (ring_h == 6'h00) jack_ptt <= 1'b1;
            else if (ring_h == 6'h3F) jack_ptt <= 1'b0;
        end
    end

    // ===================== radio domain (clk, clk_2x) =====================
    logic [2:0]  rst_s = 3'b111;
    logic        rst_r;
    always_ff @(posedge clk or negedge pll_locked) begin
        if (!pll_locked) rst_s <= 3'b111;
        else rst_s <= {rst_s[1:0], ~setup_done};
    end
    assign rst_r = rst_s[2];
    assign radio_running = ~rst_r;

    logic [2:0]  cmd_s = 3'b000;
    logic [1:0]  run_s = 2'b00, ptt_s = 2'b00, pa_s = 2'b00, lb_s = 2'b00;
    logic [1:0]  key_s = 2'b00, jptt_s = 2'b00, go_s = 2'b00;
    logic        cmd_rqst = 1'b0, rst_channels = 1'b0;
    logic [5:0]  cmd_addr = 6'd0;
    logic [31:0] cmd_data = 32'd0;
    logic [3:0]  nrx = 4'd0;
    logic        pa_enable = 1'b0, tr_disable = 1'b0;

    always_ff @(posedge clk) begin
        cmd_s        <= {cmd_s[1:0], cmd_tgl};
        run_s        <= {run_s[0], control[0]};
        ptt_s        <= {ptt_s[0], TX && keying == 2'b11};
        pa_s         <= {pa_s[0], TX && control[2]};
        lb_s         <= {lb_s[0], TX && control[3]};
        // The jack keys only with the TX permission bit (KEYING bit 1),
        // so the keying watchdog stops it with the host.
        key_s        <= {key_s[0], TX && jack_key && keying[1]};
        jptt_s       <= {jptt_s[0], TX && jack_ptt && keying[1]};
        go_s         <= {go_s[0], TX && (dac_ready || control[3])};
        cmd_rqst     <= 1'b0;
        rst_channels <= 1'b0;
        if (cmd_s[2] ^ cmd_s[1]) begin
            cmd_addr <= cmd_addr_c;
            cmd_data <= cmd_data_c;
            cmd_rqst <= 1'b1;
            if (cmd_addr_c == 6'h20 && cmd_data_c[3:0] != nrx) begin
                nrx          <= cmd_data_c[3:0];
                rst_channels <= 1'b1;
            end
            if (cmd_addr_c == 6'h31) begin
                pa_enable  <= cmd_data_c[8];
                tr_disable <= cmd_data_c[9];
            end
        end
        if (rst_r) begin
            nrx        <= 4'd0;
            pa_enable  <= 1'b0;
            tr_disable <= 1'b0;
        end
    end

    // Quarter-millisecond tick for the radio's timers.
    logic [14:0] qms = 15'd0;
    logic        qmsec_pulse;
    always_ff @(posedge clk) qms <= (qms == 15'd19199) ? 15'd0 : qms + 15'd1;
    assign qmsec_pulse = (qms == 15'd0);

    // AD9866 receive bus: both data and RX sync in the I/O-cell registers
    // (the sync changes up to about 3 ns after the data), clocked by
    // clk_rxcap, clk_2x about 102 ps later: that centres the capture in the
    // bus's window (slow-model setup +0.109 ns where clk_2x itself gave
    // +0.010, fast-model hold +0.174). Then into clk_2x. The half with RX
    // sync high is the low half of a sample.
    logic [5:0]  rx_d0, rx_d1, rx_d2;
    logic        rxsync_d0, rxsync_d1;
    logic [11:0] rx_asm = 12'd0, adc = 12'd0;
    always_ff @(posedge clk_rxcap) begin
        rx_d0     <= ad_rx;
        rxsync_d0 <= ad_rxsync;
    end
    always_ff @(posedge clk_2x) begin
        rx_d1     <= rx_d0;
        rx_d2     <= rx_d1;
        rxsync_d1 <= rxsync_d0;
        if (rxsync_d1) rx_asm <= {rx_d2, rx_d1};
    end
    always_ff @(posedge clk) begin
        adc       <= rx_asm;
        adc_ovl_r <= (adc == 12'h7FF) || (adc == 12'h800);
    end

    // Transmit FIFO: samples from the Pi's TX clock to the radio core (clk).
    // The core takes PTT from the samples (with tx_tvalid), drains the FIFO
    // while not transmitting, and waits its TX start latency after PTT
    // before sending samples; the host sends samples only while it
    // transmits. Never cleared (the write side's clock runs only while the
    // Pi sends).
    logic        txf_wr, txf_valid, txf_take, tx_tready;
    logic [31:0] txf_wdata, txf_rdata;
    logic [11:0] txf_free;
    rbv_afifo #(.W(32), .AW(11)) txfifo_i (
        .wclk(pi_tx_clk), .wclr(1'b0), .wen(txf_wr & TX), .wdata(txf_wdata), .wfree(txf_free),
        .rclk(clk), .rtake(txf_take), .rvalid(txf_valid), .rdata(txf_rdata)
    );
    assign txf_take = tx_tready & txf_valid;

    // Radio core.
    logic [23:0] rx_tdata;
    logic        rx_tlast, rx_tvalid, rx_tready;
    logic [1:0]  rx_tuser;
    logic [11:0] tx_data_dac;
    logic        ptt_r, core_tx_on;

    // Keying reaches the core only with the transmit path ready.
    assign ptt_r = TX && ptt_s[1] && go_s[1];
    // Power the transmit path for any keying source, and until the core
    // has finished (its hang time).
    assign tx_power = TX && run_s[1] && !lb_s[1] &&
                      (ptt_s[1] || key_s[1] || jptt_s[1] || core_tx_on);

    rbv_core #(.NR(NR), .FIR_MAX_DEPTH(FIR_MAX_DEPTH)) radio_i (
        .clk(clk), .clk_2x(clk_2x),
        .rst_channels(rst_channels | rst_r | !run_s[1]), .rst_all(rst_r | !run_s[1]),
        .rst_nco(1'b0), .run(TX && run_s[1]), .qmsec_pulse(qmsec_pulse),
        .ds_cmd_ptt(ptt_r),
        .ext_keydown(TX && key_s[1] && go_s[1]), .ext_ptt(TX && jptt_s[1] && go_s[1]),
        .tx_on(core_tx_on), .cw_on(cw_on),
        .tx_tdata(txf_rdata), .tx_tptt(ptt_r), .tx_tvalid(TX && txf_valid),
        .tx_tready(tx_tready), .tx_data_dac(tx_data_dac),
        .rx_data_adc(adc),
        .rx_tdata(rx_tdata), .rx_tlast(rx_tlast), .rx_tready(rx_tready),
        .rx_tvalid(rx_tvalid), .rx_tuser(rx_tuser),
        .cmd_addr(cmd_addr), .cmd_data(cmd_data), .cmd_rqst(cmd_rqst)
    );
    assign tx_on = TX && core_tx_on;

    // Underruns: the core transmitting and wanting a sample with none there.
    logic [31:0] tx_under_r = 32'd0;
    always_ff @(posedge clk)
        if (tx_on && tx_tready && !txf_valid && !cw_on) tx_under_r <= tx_under_r + 32'd1;
    assign tx_under_count = tx_under_r;

    // PA lines, registered in this domain, low unless every gate is open.
    logic keyed, perm_ok;
    assign perm_ok = TX && keying[1];
    logic [1:0] perm_s = 2'b00;
    always_ff @(posedge clk) perm_s <= {perm_s[0], perm_ok};
    assign keyed = TX && (tx_on || jptt_s[1]) && run_s[1] && perm_s[1] && pa_s[1] && !lb_s[1];
    logic [3:0] pa_q = 4'd0;
    always_ff @(posedge clk) begin
        if (rst_r) pa_q <= 4'd0;
        else pa_q <= {keyed && pa_enable, keyed && pa_enable,
                      keyed && (pa_enable || !tr_disable), keyed};
    end
    assign pa_out = {pa_q[3], pa_q[2], pa_q[1], pa_q[0]};

    // AD9866 transmit bus, as the Hermes-Lite 2 gateware drives it: each
    // 12-bit sample as two 6-bit halves at twice the sample rate, the high
    // half with TX sync low, then the low half with TX sync high, from the
    // I/O-cell registers. TX quiet (active low) is high while the core
    // transmits, in loopback too: held low it keeps the AD9866 from taking
    // TX words at all (measured: digital loopback returned exact zeros). In
    // loopback the TxDAC and IAMP stay powered down by register 0x01.
    logic        tx_en_d1 = 1'b0, tx_sync = 1'b0;
    logic [11:0] tx_hold = 12'd0;
    logic [5:0]  ad_tx_q = 6'd0;
    logic        ad_txsync_q = 1'b0, ad_txquiet_q = 1'b0;
    always_ff @(posedge clk_2x) begin
        tx_en_d1 <= tx_on;
        tx_sync  <= ~tx_sync;
        if (tx_en_d1) begin
            if (tx_sync) begin
                tx_hold <= tx_data_dac;
                ad_tx_q <= tx_hold[5:0];
            end else begin
                ad_tx_q <= tx_hold[11:6];
            end
            ad_txsync_q <= tx_sync;
        end else begin
            ad_tx_q     <= 6'd0;
            ad_txsync_q <= 1'b0;
        end
        ad_txquiet_q <= tx_en_d1;
    end
    assign ad_tx        = TX ? ad_tx_q : 6'd0;
    assign ad_txsync    = TX ? ad_txsync_q : 1'b0;
    assign ad_txquiet_n = TX ? ad_txquiet_q : 1'b0;

    // Receive FIFO: {index in frame, value}. The index restarts after the
    // last value of a frame and on every receiver-count change.
    logic [3:0]  widx = 4'd0;
    logic [10:0] wfree;
    always_ff @(posedge clk) begin
        if (rst_r || rst_channels) widx <= 4'd0;
        else if (rx_tvalid) widx <= rx_tlast ? 4'd0 : widx + 4'd1;
        fifo_full_r <= run_s[1] && (wfree < 11'd16);
    end
    assign rx_tready = run_s[1] && (wfree >= 11'd16);

    // Never cleared: its read side runs on the Pi's RX clock, which stands
    // still whenever the Pi stops its state machine (the released PIO
    // image cleared this FIFO and could lock up, docs/fault-rx-lockup.md).
    // Words left in it when RX stops are read out when it starts again; the
    // driver resynchronises on the index.
    logic        lk_valid, lk_take;
    logic [27:0] lk_word;
    rbv_afifo #(.W(28), .AW(10)) fifo_i (
        .wclk(clk), .wclr(1'b0), .wen(rx_tvalid), .wdata({widx, rx_tdata}), .wfree(wfree),
        .rclk(pi_rx_clk), .rtake(lk_take), .rvalid(lk_valid), .rdata(lk_word)
    );

    // ====================== Pi clock domains ======================
    rbv_pio_rx pio_rx_i (
        .clk(pi_rx_clk), .word_valid(lk_valid), .word(lk_word), .word_take(lk_take),
        .nib(pi_rx_data), .ready(pi_rx_ready), .words(link_tx_words)
    );

    logic        ovf_flag = 1'b0;
    logic        tx_ready_w;
    rbv_pio_tx #(.AW(11)) pio_tx_i (
        .clk(pi_tx_clk), .din(pi_tx_data), .ready(tx_ready_w), .wfree(txf_free),
        .wen(txf_wr), .wdata(txf_wdata), .words(link_rx_words), .overflows(tx_ovf_count)
    );
    // The receive image never asks the Pi for transmit words.
    assign pi_tx_ready = TX ? tx_ready_w : 1'b0;
    always_ff @(posedge pi_tx_clk)
        if (tx_ovf_count != 32'd0) ovf_flag <= 1'b1;
    assign ovf_flag_l = ovf_flag;

endmodule
