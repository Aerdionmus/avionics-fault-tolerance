library ieee;
use ieee.std_logic_1164.all;

entity tb_record_fault_adapter_unit is
end entity tb_record_fault_adapter_unit;

architecture test of tb_record_fault_adapter_unit is
    signal clk                 : std_logic := '0';
    signal rst_n               : std_logic := '0';
    signal simulation_done     : std_logic := '0';
    signal request_accept      : std_logic := '0';
    signal raw_valid           : std_logic := '1';
    signal raw_sequence_id     : std_logic_vector(15 downto 0) := x"ABCD";
    signal raw_data            : std_logic_vector(15 downto 0) := x"1234";
    signal fault_enable        : std_logic := '0';
    signal fault_type          : std_logic_vector(1 downto 0) := "00";
    signal data_xor_mask       : std_logic_vector(15 downto 0) := (others => '0');
    signal sequence_xor_mask   : std_logic_vector(15 downto 0) := (others => '0');
    signal delay_cycles        : natural range 0 to 255 := 0;
    signal adapted_valid       : std_logic;
    signal adapted_sequence_id : std_logic_vector(15 downto 0);
    signal adapted_data        : std_logic_vector(15 downto 0);
begin
    dut : entity work.tb_record_fault_adapter
        port map (
            clk                 => clk,
            rst_n               => rst_n,
            request_accept      => request_accept,
            raw_valid           => raw_valid,
            raw_sequence_id     => raw_sequence_id,
            raw_data            => raw_data,
            fault_enable        => fault_enable,
            fault_type          => fault_type,
            data_xor_mask       => data_xor_mask,
            sequence_xor_mask   => sequence_xor_mask,
            delay_cycles        => delay_cycles,
            adapted_valid       => adapted_valid,
            adapted_sequence_id => adapted_sequence_id,
            adapted_data        => adapted_data
        );

    clock_generation : process
    begin
        while simulation_done = '0' loop
            clk <= not clk;
            wait for 5 ns;
        end loop;
        wait;
    end process clock_generation;

    stimulus : process
        procedure accept_profile is
        begin
            wait until falling_edge(clk);
            request_accept <= '1';
            wait until rising_edge(clk);
            wait for 1 ns;
            request_accept <= '0';
        end procedure accept_profile;
    begin
        wait until rising_edge(clk);
        wait for 1 ns;
        assert adapted_valid = '1' and
               adapted_sequence_id = raw_sequence_id and
               adapted_data = raw_data
            report "synchronous reset did not restore normal pass-through"
            severity error;
        rst_n <= '1';

        accept_profile;
        assert adapted_valid = '1' and
               adapted_sequence_id = x"ABCD" and
               adapted_data = x"1234"
            report "NORMAL did not pass the raw record through"
            severity error;

        raw_sequence_id <= x"0102";
        raw_data <= x"5678";
        wait for 1 ns;
        assert adapted_valid = '1' and
               adapted_sequence_id = x"0102" and
               adapted_data = x"5678"
            report "raw sequence/data were registered instead of propagating"
            severity error;

        fault_enable <= '1';
        fault_type <= "01";
        data_xor_mask <= x"00FF";
        sequence_xor_mask <= x"0000";
        delay_cycles <= 0;
        accept_profile;
        assert adapted_valid = '1' and
               adapted_sequence_id = x"0102" and
               adapted_data = x"5687"
            report "DATA_CORRUPTION did not XOR the raw data"
            severity error;

        fault_enable <= '1';
        fault_type <= "10";
        data_xor_mask <= x"FFFF";
        accept_profile;
        assert adapted_valid = '0' and
               adapted_sequence_id = x"0102" and
               adapted_data = x"5678"
            report "VALID_SUPPRESSION did not suppress only validity"
            severity error;

        fault_enable <= '1';
        fault_type <= "11";
        sequence_xor_mask <= x"00FF";
        accept_profile;
        assert adapted_valid = '1' and
               adapted_sequence_id = x"01FD" and
               adapted_data = x"5678"
            report "STALE_SEQUENCE did not XOR the raw sequence ID"
            severity error;

        fault_enable <= '1';
        fault_type <= "01";
        data_xor_mask <= x"000F";
        sequence_xor_mask <= x"0000";
        delay_cycles <= 0;
        accept_profile;
        fault_enable <= '0';
        fault_type <= "11";
        data_xor_mask <= x"FFFF";
        sequence_xor_mask <= x"FFFF";
        wait for 1 ns;
        assert adapted_valid = '1' and
               adapted_sequence_id = x"0102" and
               adapted_data = x"5677"
            report "fault profile changed after request acceptance"
            severity error;

        fault_enable <= '0';
        fault_type <= "00";
        delay_cycles <= 0;
        accept_profile;
        wait for 1 ns;
        assert adapted_valid = '1'
            report "D=0 record was not available after acceptance settled"
            severity error;

        delay_cycles <= 1;
        accept_profile;
        assert adapted_valid = '0'
            report "D=1 record became valid before one post-acceptance edge"
            severity error;
        wait until falling_edge(clk);
        assert adapted_valid = '0'
            report "D=1 record became valid before its release edge"
            severity error;
        wait until rising_edge(clk);
        wait for 1 ns;
        assert adapted_valid = '1'
            report "D=1 record did not become valid after one post-acceptance edge"
            severity error;

        delay_cycles <= 2;
        accept_profile;
        delay_cycles <= 0;
        assert adapted_valid = '0'
            report "D=2 record became valid at acceptance"
            severity error;
        wait until rising_edge(clk);
        wait for 1 ns;
        assert adapted_valid = '0'
            report "D=2 record became valid before two post-acceptance edges"
            severity error;
        wait until falling_edge(clk);
        assert adapted_valid = '0'
            report "D=2 record became valid before its second release edge"
            severity error;
        wait until rising_edge(clk);
        wait for 1 ns;
        assert adapted_valid = '1'
            report "D=2 record did not become valid after two post-acceptance edges"
            severity error;

        -- Establish an observable corruption profile before testing reset.
        fault_enable <= '1';
        fault_type <= "01";
        data_xor_mask <= x"000F";
        delay_cycles <= 0;
        accept_profile;
        assert adapted_valid = '1' and
               adapted_data = (raw_data xor x"000F")
            report "reset test could not establish the active corruption profile"
            severity error;

        -- Assert reset between clock edges. A synchronous reset must not
        -- clear the active profile until the next rising edge.
        wait until falling_edge(clk);
        rst_n <= '0';
        wait for 1 ns;
        assert adapted_valid = '1' and
               adapted_data = (raw_data xor x"000F")
            report "adapter responded to reset before the active clock edge"
            severity error;

        wait until rising_edge(clk);
        wait for 1 ns;
        assert adapted_valid = '1' and
               adapted_sequence_id = raw_sequence_id and
               adapted_data = raw_data
            report "synchronous reset did not clear the profile and delay counter"
            severity error;

        report "RECORD FAULT ADAPTER TESTS PASSED" severity note;
        simulation_done <= '1';
        wait;
    end process stimulus;
end architecture test;
