// Niagara's external VSC register window (VSCEqu.a). With no external
// scanout connected, open sense lines read high except when driven low.
module pb030_vsc_regs (
    input  wire        clk,
    input  wire        reset_n,
    input  wire        write_reg,
    input  wire [7:0]  addr,
    input  wire [7:0]  data_in,
    output wire [7:0]  data_out
);
    reg [7:0] registers [0:127];
    reg [2:0] sense_drive;
    wire implemented = addr == 8'h08 || addr == 8'h0c || addr == 8'h10 ||
                       (addr >= 8'h40 && addr <= 8'h61) || addr == 8'h70;
    assign data_out = addr == 8'h04 ? {1'b0, ~sense_drive, 1'b0, sense_drive} :
                      implemented ? registers[addr[6:0]] : 8'd0;
    integer i;
    always @(posedge clk) begin
        if (!reset_n) begin
            sense_drive <= 0;
            for (i = 0; i < 128; i = i + 1) registers[i] <= 0;
        end else if (write_reg) begin
            if (addr == 8'h04) sense_drive <= data_in[2:0];
            else if (implemented) registers[addr[6:0]] <= data_in;
        end
    end
endmodule
