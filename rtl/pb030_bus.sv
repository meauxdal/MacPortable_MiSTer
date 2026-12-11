`include "rtl/pb030_bus.vh"

// Jaws CPU GLU. TG68K supplies physical addresses after PMMU translation.
// The GLU also accepts the low 24-bit ROM, video and I/O aliases.
module pb030_bus (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        cpu_phi,
    input  wire [31:0] cpu_addr,
    input  wire        cpu_as_n,
    input  wire        cpu_ds_n,
    input  wire        cpu_read,
    input  wire [2:0]  cpu_fc,
    input  wire [1:0]  cpu_size,
    input  wire [31:0] cpu_wdata,
    output reg  [31:0] cpu_rdata,
    output reg  [1:0]  dsack_n,
    output reg         berr,
    output wire [2:0]  ipl_n,
    input  wire        via_irq,
    input  wire        misc_irq,
    input  wire        scc_irq,
    input  wire        fpu_present,
    input  wire [3:0]  ram_mb,
    input  wire [1:0]  clock_id,
    output reg         overlay = 1,
    output wire        econo_mode,
    output wire        ram_refresh_only,
    output reg         power_cycle,
    output wire [7:0]  clock_control,
    output wire        combo_mode,
    output reg  [3:0]  target,
    output wire [23:0] device_addr,
    output wire        device_start,
    output wire [3:0]  byte_enable,
    output reg  [7:0]  register_wdata,
    input  wire [31:0] device_rdata,
    input  wire        device_done,
    input  wire        device_error
);
    wire active = !cpu_as_n && !cpu_ds_n;
    wire cpu_space = cpu_fc == 3'b111;
    wire low = cpu_addr[31:24] == 0;
    wire direct_rom = cpu_addr[31:28] == 4'h4 ||
                      (low && cpu_addr[23:20] == 4'h8);
    wire io_space = cpu_addr[31:25] == 7'h28 ||
                    (low && cpu_addr[23:20] == 4'hf);
    wire lcd_space = cpu_addr[31:16] == 16'hfee0 ||
                     (low && cpu_addr[23:16] == 8'he0);
    wire [23:0] ram_limit = {ram_mb, 20'd0};
    wire ram_space = low && cpu_addr[23:0] < ram_limit;
    wire shadow = overlay && low && cpu_addr[23:20] == 0;

    assign device_addr = cpu_addr[23:0];
    assign ipl_n = ~(scc_irq ? 3'd4 : misc_irq ? 3'd2 : via_irq ? 3'd1 : 3'd0);

    // Dynamic bus sizing uses the high byte for 8-bit ports, high word
    // for 16-bit ports, and natural byte lanes for 32-bit ports.
    wire [3:0] size_mask = cpu_size == 2'b01 ? 4'b1000 :
                           cpu_size == 2'b10 ? 4'b1100 :
                           cpu_size == 2'b11 ? 4'b1110 : 4'b1111;
    assign byte_enable = size_mask >> cpu_addr[1:0];
    always @* begin
        case (cpu_addr[1:0])
            2'd0: register_wdata = cpu_wdata[31:24];
            2'd1: register_wdata = cpu_wdata[23:16];
            2'd2: register_wdata = cpu_wdata[15:8];
            2'd3: register_wdata = cpu_wdata[7:0];
        endcase
    end

    reg [1:0] width_ack;
    always @* begin
        target = `PB030_NONE;
        width_ack = 2'b00;
        if (cpu_space) begin
            if (cpu_addr[19:16] == 4'hf) target = `PB030_IACK;
            else if (fpu_present && cpu_addr[19:13] == 7'b0010001) target = `PB030_FPU;
        end else if (cpu_read && (direct_rom || shadow)) begin
            target = `PB030_ROM;
        end else if (ram_space) begin
            target = `PB030_RAM;
        end else if (lcd_space) begin
            target = `PB030_DISPLAY;
            width_ack = 2'b01;
        end else if (io_space) begin
            width_ack = 2'b10;
            case (cpu_addr[19:13])
                7'h00: target = `PB030_VIA;
                7'h01: target = `PB030_MISC;
                7'h02: target = `PB030_SCC;
                7'h03: target = `PB030_SCSI_DMA;
                7'h08: target = `PB030_SCSI;
                7'h09: if (cpu_read && cpu_addr[12:2] == 11'h018) target = `PB030_SCSI_DMA;
                7'h0a: target = `PB030_EASC;
                7'h0b: target = `PB030_SWIM;
                default: if (cpu_addr[19:18] == 2'b10) target = `PB030_JAWS;
            endcase
        end
    end

    reg [7:0] ram_wait, rom_wait, econo, refresh_mode, combo;
    reg [7:0] clock_select;
    reg [7:0] bank_a, bank_b, bank_c;
    assign econo_mode = econo[0];
    assign ram_refresh_only = refresh_mode[0];
    assign combo_mode = combo[0];
    assign clock_control = clock_select;
    wire [5:0] jaws_reg = cpu_addr[17:12];
    reg [7:0] jaws_rdata;
    always @* begin
        case (jaws_reg)
            6'h00: jaws_rdata = ram_wait;
            6'h04: jaws_rdata = econo;
            6'h06: jaws_rdata = rom_wait;
            6'h10: jaws_rdata = bank_a;
            6'h12: jaws_rdata = bank_b;
            6'h14: jaws_rdata = bank_c;
            6'h22: jaws_rdata = clock_select;
            6'h30: jaws_rdata = combo;
            6'h32: jaws_rdata = refresh_mode;
            6'h34: jaws_rdata = {6'd0, clock_id};
            default: jaws_rdata = 0;
        endcase
    end

    reg started, completed, responded;
    reg [7:0] wait_left;
    wire local_access = target == `PB030_JAWS || target == `PB030_IACK;
    wire decoded = target != `PB030_NONE;
    assign device_start = reset_n && active && !started && decoded && !local_access;

    always @(posedge clk) begin
        power_cycle <= 0;
        if (!reset_n) begin
            overlay <= 1;
            ram_wait <= 0;
            rom_wait <= 0;
            econo <= 0;
            refresh_mode <= 0;
            combo <= 0;
            clock_select <= 0;
            bank_a <= 0;
            bank_b <= 0;
            bank_c <= 0;
        end else if (active && !started) begin
            if (target == `PB030_ROM && direct_rom) overlay <= 0;
            if (target == `PB030_JAWS && !cpu_read) begin
                case (jaws_reg)
                    6'h00: ram_wait <= register_wdata;
                    6'h04: econo <= register_wdata;
                    6'h06: rom_wait <= register_wdata;
                    6'h10: bank_a <= register_wdata;
                    6'h12: bank_b <= register_wdata;
                    6'h14: bank_c <= register_wdata;
                    6'h20: power_cycle <= 1;
                    6'h22: clock_select <= register_wdata;
                    6'h30: combo <= register_wdata;
                    6'h32: refresh_mode <= register_wdata;
                    default: ;
                endcase
            end
        end
    end

    always @(posedge clk) begin
        if (!reset_n || !active) begin
            started <= 0;
            completed <= 0;
            responded <= 0;
            wait_left <= 0;
            dsack_n <= 2'b11;
            berr <= 0;
        end else begin
            started <= 1;
            if (!started)
                wait_left <= target == `PB030_ROM ? rom_wait :
                             target == `PB030_RAM ? ram_wait : 8'd0;
            else if (cpu_phi && wait_left != 0) wait_left <= wait_left - 1'b1;
            if (!completed && (local_access || device_done)) begin
                completed <= 1;
                cpu_rdata <= target == `PB030_JAWS ? {4{jaws_rdata}} : device_rdata;
            end
            if (!responded) begin
                if (!decoded || device_error) begin
                    berr <= 1;
                    responded <= 1;
                end else if (started && completed && wait_left == 0) begin
                    dsack_n <= width_ack;
                    responded <= 1;
                end
            end
        end
    end
endmodule
