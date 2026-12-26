-- BENCH ONLY (tb_c264_drive.v): the built-in drive (cores/common/cbm_drive/cbm_drive_l2.vhd) with the generics of layer2_c264.v and nothing on its snoop port,
-- as a top `ghdl synth` can turn into Verilog.
library ieee;
use ieee.std_logic_1164.all;

entity c264_drive_sim is
port (
    clock, reset                      : in  std_logic;
    tick_16MHz, tick_4MHz, tick_1kHz  : in  std_logic;
    io_write                          : in  std_logic;
    io_addr                           : in  std_logic_vector(23 downto 0);
    io_wdata                          : in  std_logic_vector(7 downto 0);
    dp_req_tgl                        : out std_logic;
    dp_addr                           : out std_logic_vector(25 downto 0);
    dp_we                             : out std_logic;
    dp_wdata                          : out std_logic_vector(31 downto 0);
    dp_be                             : out std_logic_vector(3 downto 0);
    dp_done_tgl                       : in  std_logic;
    dp_rdata                          : in  std_logic_vector(127 downto 0);
    iec_atn_i, iec_clk_i, iec_data_i  : in  std_logic;
    iec_clk_o, iec_data_o             : out std_logic );
end entity;

architecture sim of c264_drive_sim is
begin
    drv: entity work.cbm_drive_l2
    generic map (
        g_cpu_tag => X"01", g_floppy_tag => X"02", g_disk_tag => X"03", g_audio_tag => X"04",
        g_audio_base => X"0EC0000", g_ram_base => X"0EE0000" )
    port map (
        clock => clock, reset => reset, tick_16MHz => tick_16MHz, tick_4MHz => tick_4MHz, tick_1kHz => tick_1kHz,
        io_read => '0', io_write => io_write, io_addr => io_addr, io_wdata => io_wdata, io_rdata => open, io_ack => open, io_nc => open, io_irq => open,
        dp_req_tgl => dp_req_tgl, dp_addr => dp_addr, dp_we => dp_we, dp_wdata => dp_wdata, dp_be => dp_be,
        dp_done_tgl => dp_done_tgl, dp_rdata => dp_rdata,
        snoop_tag => X"00", snoop_request => '0', snoop_rwn => '1', snoop_addr => (others => '0'), snoop_be => X"0", snoop_wdata => X"00000000",
        snoop_rdata => X"00000000", snoop_rack => '0', snoop_rack_tag => X"00", snoop_dack_tag => X"00",
        drive_stop => '0', halt => '0', c64_reset_n => '1', iec_reset_n => '1',
        iec_atn_i => iec_atn_i, iec_clk_i => iec_clk_i, iec_data_i => iec_data_i, iec_srq_i => '1', iec_srq_o => open,
        iec_clk_o => iec_clk_o, iec_data_o => iec_data_o, leds_n => open );
end architecture;
