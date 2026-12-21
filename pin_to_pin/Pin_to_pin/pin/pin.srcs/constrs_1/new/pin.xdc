## clock, 12 MHz
set_property -dict { PACKAGE_PIN L17 IOSTANDARD LVCMOS33 } [get_ports port_clk]
create_clock -period 83.333 -name sys_clk [get_ports port_clk]

## reset (button BTN0, reads 1 when pressed, matches your active-high port_reset)
set_property -dict { PACKAGE_PIN A18 IOSTANDARD LVCMOS33 } [get_ports port_reset]

## USB-UART to the PC
set_property -dict { PACKAGE_PIN J17 IOSTANDARD LVCMOS33 } [get_ports port_rx]   ;# PC -> FPGA
set_property -dict { PACKAGE_PIN J18 IOSTANDARD LVCMOS33 } [get_ports port_tx]   ;# FPGA -> PC

## serial link, Pmod JA: jumper JA1 to JA2 for the loopback test
#set_property -dict { PACKAGE_PIN G17 IOSTANDARD LVCMOS33 } [get_ports port_data_out_ser]  ;# JA1
#set_property -dict { PACKAGE_PIN G19 IOSTANDARD LVCMOS33 } [get_ports port_data_in_des]   ;# JA2
## serial link, DIP pins 47 -> 48: bridge them with a jumper for the loopback test
set_property -dict { PACKAGE_PIN U8 IOSTANDARD LVCMOS33 SLEW FAST DRIVE 12 } [get_ports port_data_out_ser]  ;# DIP 47
set_property -dict { PACKAGE_PIN M3 IOSTANDARD LVCMOS33 } [get_ports port_data_in_des]                       ;# DIP 48
## no clock relationship on these
set_false_path -from [get_ports {port_rx port_reset port_data_in_des}]
set_false_path -to   [get_ports {port_tx port_data_out_ser}]

set_property -dict { PACKAGE_PIN A17 IOSTANDARD LVCMOS33 } [get_ports port_led_locked]     ;# LED0
set_property -dict { PACKAGE_PIN C16 IOSTANDARD LVCMOS33 } [get_ports port_led_locked_rx]  ;


set_property -dict { PACKAGE_PIN A15 IOSTANDARD LVCMOS33 } [get_ports port_dbg_later]    ;# DIP 7
set_property -dict { PACKAGE_PIN W4  IOSTANDARD LVCMOS33 } [get_ports port_dbg_earlier]  ;# DIP 40
set_false_path -to [get_ports {port_dbg_later port_dbg_earlier}]

set_false_path -to [get_ports {port_led_locked port_led_locked_rx}]


# rx clock gets its own group: its phase slides at run time, so it's related to nothing
set_clock_groups -asynchronous \
    -group [get_clocks sys_clk] \
    -group [get_clocks {sig_mmcm_out sig_psclk_raw}] \
    -group [get_clocks sig_mmcm_out_rx]



set_clock_groups -asynchronous -group [get_clocks -of_objects [get_pins -hierarchical -filter {NAME =~ *inst_mmcm_rsa/CLKOUT0}]]


# LED1