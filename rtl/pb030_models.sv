// SPDX-License-Identifier: GPL-2.0-or-later
// Copyright (C) 2026 Elle Ball

// Index zero is the unchanged Portable/PB100 selector on OSD bit 19.
module pb030_models (
    input  wire [2:0] model,
    output wire       enabled,
    output wire       niagara,
    output wire       fpu_present,
    output wire       active_matrix,
    output wire [1:0] clock_id,
    output wire [3:0] ram_mb
);
    assign enabled = model != 0;
    assign niagara = model >= 3'd5;
    assign fpu_present = model == 3'd4 || model == 3'd7;
    assign active_matrix = fpu_present;
    assign clock_id = model <= 3'd1 ? 2'd0 : model <= 3'd5 ? 2'd1 : 2'd2;
    assign ram_mb = model >= 3'd3 ? 4'd4 : 4'd2;
endmodule
