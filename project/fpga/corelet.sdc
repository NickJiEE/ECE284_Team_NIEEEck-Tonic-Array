# Timing constraints for corelet (Part 1 Step 5). The period is only a target; report Fmax at the slow corner.
create_clock -name clk -period 10.000 [get_ports {clk}]
derive_clock_uncertainty
