library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.avft_types_pkg.all;

entity tb_avft_core is
    generic (
        CAL_OFFSET                   : natural range 0 to 65535 := 16;
        LANE_RESPONSE_TIMEOUT_CYCLES : positive := 2;
        MISMATCH_PERSISTENCE         : positive := 2;
        STANDBY_QUALIFY_SAMPLES      : positive := 3
    );
end entity tb_avft_core;

architecture test of tb_avft_core is
    signal clk             : std_logic := '0';
    signal rst_n           : std_logic := '0';
    signal simulation_done : std_logic := '0';

    signal sample_valid       : std_logic := '0';
    signal sample_ready       : std_logic;
    signal sample_data        : std_logic_vector(15 downto 0) := (others => '0');
    signal sample_sequence_id : std_logic_vector(15 downto 0) := (others => '0');
    signal request_accept     : std_logic;

    signal captured_sample_data : std_logic_vector(15 downto 0);
    signal captured_sequence_id : std_logic_vector(15 downto 0);

    signal raw_a_valid       : std_logic;
    signal raw_a_sequence_id : std_logic_vector(15 downto 0);
    signal raw_a_data        : std_logic_vector(15 downto 0);
    signal raw_b_valid       : std_logic;
    signal raw_b_sequence_id : std_logic_vector(15 downto 0);
    signal raw_b_data        : std_logic_vector(15 downto 0);
    signal raw_c_valid       : std_logic;
    signal raw_c_sequence_id : std_logic_vector(15 downto 0);
    signal raw_c_data        : std_logic_vector(15 downto 0);
    signal raw_d_valid       : std_logic;
    signal raw_d_sequence_id : std_logic_vector(15 downto 0);
    signal raw_d_data        : std_logic_vector(15 downto 0);

    signal adapter_a_valid       : std_logic;
    signal adapter_a_sequence_id : std_logic_vector(15 downto 0);
    signal adapter_a_data        : std_logic_vector(15 downto 0);
    signal adapter_b_valid       : std_logic;
    signal adapter_b_sequence_id : std_logic_vector(15 downto 0);
    signal adapter_b_data        : std_logic_vector(15 downto 0);
    signal adapter_c_valid       : std_logic;
    signal adapter_c_sequence_id : std_logic_vector(15 downto 0);
    signal adapter_c_data        : std_logic_vector(15 downto 0);
    signal adapter_d_valid       : std_logic;
    signal adapter_d_sequence_id : std_logic_vector(15 downto 0);
    signal adapter_d_data        : std_logic_vector(15 downto 0);

    signal fault_enable_a      : std_logic := '0';
    signal fault_type_a        : std_logic_vector(1 downto 0) := "00";
    signal data_xor_mask_a     : std_logic_vector(15 downto 0) := (others => '0');
    signal sequence_xor_mask_a : std_logic_vector(15 downto 0) := (others => '0');
    signal delay_cycles_a      : natural range 0 to 255 := 0;
    signal fault_enable_b      : std_logic := '0';
    signal fault_type_b        : std_logic_vector(1 downto 0) := "00";
    signal data_xor_mask_b     : std_logic_vector(15 downto 0) := (others => '0');
    signal sequence_xor_mask_b : std_logic_vector(15 downto 0) := (others => '0');
    signal delay_cycles_b      : natural range 0 to 255 := 0;
    signal fault_enable_c      : std_logic := '0';
    signal fault_type_c        : std_logic_vector(1 downto 0) := "00";
    signal data_xor_mask_c     : std_logic_vector(15 downto 0) := (others => '0');
    signal sequence_xor_mask_c : std_logic_vector(15 downto 0) := (others => '0');
    signal delay_cycles_c      : natural range 0 to 255 := 0;
    signal fault_enable_d      : std_logic := '0';
    signal fault_type_d        : std_logic_vector(1 downto 0) := "00";
    signal data_xor_mask_d     : std_logic_vector(15 downto 0) := (others => '0');
    signal sequence_xor_mask_d : std_logic_vector(15 downto 0) := (others => '0');
    signal delay_cycles_d      : natural range 0 to 255 := 0;

    signal response_valid       : std_logic;
    signal response_ready       : std_logic := '0';
    signal response_sequence_id : std_logic_vector(15 downto 0);
    signal result_valid         : std_logic;
    signal result_data          : std_logic_vector(15 downto 0);
    signal result_quality       : result_quality_t;
    signal diagnostic_event     : std_logic;
    signal outlier_id_valid_out : std_logic;
    signal outlier_id_out       : std_logic_vector(1 downto 0);

    signal system_mode           : system_mode_t;
    signal active_replica_mask   : std_logic_vector(3 downto 0);
    signal suspect_replica_mask  : std_logic_vector(3 downto 0);
    signal isolated_replica_mask : std_logic_vector(3 downto 0);
    signal standby_ready         : std_logic;

    function golden_result(
        sample_value : std_logic_vector(15 downto 0);
        offset_value : natural
    ) return std_logic_vector is
        variable total : integer;
    begin
        total := to_integer(unsigned(sample_value)) + integer(offset_value);
        if total > 65535 then
            total := 65535;
        end if;
        return std_logic_vector(to_unsigned(total, 16));
    end function golden_result;

    procedure check_response(
        scenario_name : in string;
        expected_sequence_id : in std_logic_vector(15 downto 0);
        expected_data : in std_logic_vector(15 downto 0);
        expected_quality : in result_quality_t;
        expected_diagnostic : in std_logic;
        expected_outlier_valid : in std_logic;
        expected_outlier_id : in std_logic_vector(1 downto 0);
        expected_mode : in system_mode_t;
        expected_active_mask : in std_logic_vector(3 downto 0);
        expected_suspect_mask : in std_logic_vector(3 downto 0);
        expected_isolated_mask : in std_logic_vector(3 downto 0)
    ) is
    begin
        assert response_valid = '1' and response_ready = '0'
            report scenario_name & ": response was not held for checking"
            severity error;
        assert result_valid = '1'
            report scenario_name & ": expected a valid result"
            severity error;
        assert response_sequence_id = expected_sequence_id
            report scenario_name & ": response sequence ID mismatch"
            severity error;
        assert result_data = expected_data
            report scenario_name & ": result differs from the golden result"
            severity error;
        assert result_quality = expected_quality
            report scenario_name & ": response quality mismatch"
            severity error;
        assert diagnostic_event = expected_diagnostic and
               outlier_id_valid_out = expected_outlier_valid
            report scenario_name & ": response diagnostic-valid mismatch"
            severity error;

        if expected_outlier_valid = '1' then
            assert outlier_id_out = expected_outlier_id
                report scenario_name & ": outlier replica ID mismatch"
                severity error;
        end if;
        assert system_mode = expected_mode and
               active_replica_mask = expected_active_mask and
               suspect_replica_mask = expected_suspect_mask and
               isolated_replica_mask = expected_isolated_mask
            report scenario_name & ": public mode or replica masks mismatch"
            severity error;
        assert standby_ready = '0' and sample_ready = '0'
            report scenario_name & ": unexpected standby or producer-ready state"
            severity error;
    end procedure check_response;

    procedure check_invalid_response(
        scenario_name : in string;
        expected_sequence_id : in std_logic_vector(15 downto 0);
        expected_diagnostic : in std_logic;
        expected_mode : in system_mode_t;
        expected_active_mask : in std_logic_vector(3 downto 0);
        expected_suspect_mask : in std_logic_vector(3 downto 0);
        expected_isolated_mask : in std_logic_vector(3 downto 0)
    ) is
    begin
        assert response_valid = '1' and response_ready = '0'
            report scenario_name & ": response was not held for checking"
            severity error;
        assert response_sequence_id = expected_sequence_id
            report scenario_name & ": response sequence ID mismatch"
            severity error;
        assert result_valid = '0' and result_data = x"0000" and
               result_quality = RESULT_QUALITY_INVALID
            report scenario_name & ": invalid-result response fields mismatch"
            severity error;
        assert diagnostic_event = expected_diagnostic and
               outlier_id_valid_out = '0'
            report scenario_name & ": invalid-result diagnostic mismatch"
            severity error;
        assert system_mode = expected_mode and
               active_replica_mask = expected_active_mask and
               suspect_replica_mask = expected_suspect_mask and
               isolated_replica_mask = expected_isolated_mask
            report scenario_name & ": public mode or replica masks mismatch"
            severity error;
        assert standby_ready = '0' and sample_ready = '0'
            report scenario_name & ": unexpected standby or producer-ready state"
            severity error;
    end procedure check_invalid_response;

    procedure wait_qualification_idle_gap is
    begin
        for idle_cycle in 1 to 2 loop
            wait until rising_edge(clk);
            wait for 1 ns;
            assert sample_valid = '0' and sample_ready = '1' and
                   response_valid = '0' and response_ready = '0'
                report "qualification idle gap unexpectedly accepted or held a transaction"
                severity error;
            assert system_mode = MODE_SPARE_QUALIFYING and
                   active_replica_mask = "0110" and
                   suspect_replica_mask = "0000" and
                   isolated_replica_mask = "0001" and
                   standby_ready = '0'
                report "mode, masks, or standby_ready changed during qualification idle gap"
                severity error;
        end loop;
    end procedure wait_qualification_idle_gap;

    procedure check_recovered_b_outlier_records(
        expected_sequence_id : in std_logic_vector(15 downto 0);
        expected_data : in std_logic_vector(15 downto 0)
    ) is
    begin
        assert adapter_b_valid = '1' and
               adapter_c_valid = '1' and
               adapter_d_valid = '1' and
               adapter_b_sequence_id = expected_sequence_id and
               adapter_c_sequence_id = expected_sequence_id and
               adapter_d_sequence_id = expected_sequence_id
            report "recovered outlier records were not all valid for the current sequence"
            severity error;
        assert adapter_c_data = expected_data and
               adapter_d_data = expected_data and
               adapter_b_data /= expected_data
            report "recovered voter inputs did not contain a matching C/D pair and B outlier"
            severity error;
    end procedure check_recovered_b_outlier_records;

    procedure submit_and_wait_for_response(
        scenario_name : in string;
        sample_value : in std_logic_vector(15 downto 0);
        sequence_value : in std_logic_vector(15 downto 0);
        corrupt_a : in boolean;
        signal sample_data_signal : inout std_logic_vector(15 downto 0);
        signal sample_sequence_id_signal : inout std_logic_vector(15 downto 0);
        signal sample_valid_signal : inout std_logic;
        signal fault_enable_a_signal : inout std_logic;
        signal fault_type_a_signal : inout std_logic_vector(1 downto 0);
        signal data_xor_mask_a_signal : inout std_logic_vector(15 downto 0);
        signal sequence_xor_mask_a_signal : inout std_logic_vector(15 downto 0);
        signal delay_cycles_a_signal : inout natural range 0 to 255
    ) is
        variable response_seen : boolean;
    begin
        wait until falling_edge(clk);
        assert sample_ready = '1' and response_valid = '0'
            report scenario_name & ": core was not ready for a new request"
            severity error;

        if corrupt_a then
            fault_enable_a_signal <= '1';
            fault_type_a_signal <= "01";
            data_xor_mask_a_signal <= x"0001";
        else
            fault_enable_a_signal <= '0';
            fault_type_a_signal <= "00";
            data_xor_mask_a_signal <= (others => '0');
        end if;
        sequence_xor_mask_a_signal <= (others => '0');
        delay_cycles_a_signal <= 0;

        sample_data_signal <= sample_value;
        sample_sequence_id_signal <= sequence_value;
        sample_valid_signal <= '1';
        wait for 1 ns;
        if corrupt_a then
            assert fault_enable_a_signal = '1' and
                   fault_type_a_signal = "01" and
                   data_xor_mask_a_signal = x"0001" and
                   delay_cycles_a_signal = 0
                report scenario_name & ": A fault profile was not set before acceptance"
                severity error;
        else
            assert fault_enable_a_signal = '0'
                report scenario_name & ": A fault was not disabled before acceptance"
                severity error;
        end if;

        wait until rising_edge(clk);
        wait for 1 ns;
        assert captured_sample_data = sample_value and
               captured_sequence_id = sequence_value
            report scenario_name & ": producer request was not captured"
            severity error;
        assert sample_ready = '0'
            report scenario_name & ": sample_ready remained high after acceptance"
            severity error;
        sample_valid_signal <= '0';

        response_seen := false;
        for response_wait_cycle in 1 to LANE_RESPONSE_TIMEOUT_CYCLES + 2 loop
            wait until rising_edge(clk);
            wait for 1 ns;
            if response_valid = '1' then
                response_seen := true;
                exit;
            end if;
        end loop;
        assert response_seen
            report scenario_name & ": timed out waiting for response_valid"
            severity error;
    end procedure submit_and_wait_for_response;

    procedure submit_duplex_and_wait_for_response(
        scenario_name : in string;
        sample_value : in std_logic_vector(15 downto 0);
        sequence_value : in std_logic_vector(15 downto 0);
        corrupt_b : in boolean;
        suppress_d : in boolean;
        expect_promotion_lookahead : in boolean;
        signal sample_data_signal : inout std_logic_vector(15 downto 0);
        signal sample_sequence_id_signal : inout std_logic_vector(15 downto 0);
        signal sample_valid_signal : inout std_logic;
        signal fault_enable_b_signal : inout std_logic;
        signal fault_type_b_signal : inout std_logic_vector(1 downto 0);
        signal data_xor_mask_b_signal : inout std_logic_vector(15 downto 0);
        signal sequence_xor_mask_b_signal : inout std_logic_vector(15 downto 0);
        signal delay_cycles_b_signal : inout natural range 0 to 255;
        signal fault_enable_d_signal : inout std_logic;
        signal fault_type_d_signal : inout std_logic_vector(1 downto 0);
        signal data_xor_mask_d_signal : inout std_logic_vector(15 downto 0);
        signal sequence_xor_mask_d_signal : inout std_logic_vector(15 downto 0);
        signal delay_cycles_d_signal : inout natural range 0 to 255
    ) is
        variable response_seen : boolean;
        variable promotion_seen : boolean;
    begin
        wait until falling_edge(clk);
        assert sample_ready = '1' and response_valid = '0'
            report scenario_name & ": core was not ready for a new request"
            severity error;

        if corrupt_b then
            fault_enable_b_signal <= '1';
            fault_type_b_signal <= "01";
            data_xor_mask_b_signal <= x"0001";
        else
            fault_enable_b_signal <= '0';
            fault_type_b_signal <= "00";
            data_xor_mask_b_signal <= (others => '0');
        end if;
        sequence_xor_mask_b_signal <= (others => '0');
        delay_cycles_b_signal <= 0;

        if suppress_d then
            fault_enable_d_signal <= '1';
            fault_type_d_signal <= "10";
        else
            fault_enable_d_signal <= '0';
            fault_type_d_signal <= "00";
        end if;
        data_xor_mask_d_signal <= (others => '0');
        sequence_xor_mask_d_signal <= (others => '0');
        delay_cycles_d_signal <= 0;

        sample_data_signal <= sample_value;
        sample_sequence_id_signal <= sequence_value;
        sample_valid_signal <= '1';
        wait for 1 ns;
        if corrupt_b then
            assert fault_enable_b_signal = '1' and
                   fault_type_b_signal = "01" and
                   data_xor_mask_b_signal = x"0001" and
                   delay_cycles_b_signal = 0
                report scenario_name & ": B fault profile was not set before acceptance"
                severity error;
        else
            assert fault_enable_b_signal = '0'
                report scenario_name & ": B fault was not disabled before acceptance"
                severity error;
        end if;
        if suppress_d then
            assert fault_enable_d_signal = '1' and
                   fault_type_d_signal = "10" and
                   delay_cycles_d_signal = 0
                report scenario_name & ": D suppression was not set before acceptance"
                severity error;
        else
            assert fault_enable_d_signal = '0' and
                   fault_type_d_signal = "00" and
                   delay_cycles_d_signal = 0
                report scenario_name & ": normal D profile was not set before acceptance"
                severity error;
        end if;

        wait until rising_edge(clk);
        wait for 1 ns;
        assert captured_sample_data = sample_value and
               captured_sequence_id = sequence_value
            report scenario_name & ": producer request was not captured"
            severity error;
        assert sample_ready = '0'
            report scenario_name & ": sample_ready remained high after acceptance"
            severity error;
        if suppress_d then
            assert adapter_d_valid = '0'
                report scenario_name & ": D suppression did not force adapted_valid low"
                severity error;
        else
            assert adapter_d_valid = '1'
                report scenario_name & ": normal D record was not valid"
                severity error;
        end if;

        sample_valid_signal <= '0';

        response_seen := false;
        promotion_seen := false;
        for response_wait_cycle in 1 to LANE_RESPONSE_TIMEOUT_CYCLES + 2 loop
            wait until falling_edge(clk);
            if expect_promotion_lookahead then
                if response_wait_cycle < LANE_RESPONSE_TIMEOUT_CYCLES then
                    assert standby_ready = '0'
                        report scenario_name & ": promotion look-ahead asserted too early"
                        severity error;
                else
                    assert standby_ready = '1'
                        report scenario_name & ": Q-th promotion look-ahead was not asserted"
                        severity error;
                    promotion_seen := true;
                end if;
            else
                assert standby_ready = '0'
                    report scenario_name & ": standby_ready asserted before the Q-th close"
                    severity error;
            end if;

            wait until rising_edge(clk);
            wait for 1 ns;
            if response_valid = '1' then
                response_seen := true;
                exit;
            end if;
        end loop;
        assert response_seen
            report scenario_name & ": timed out waiting for response_valid"
            severity error;
        assert promotion_seen = expect_promotion_lookahead
            report scenario_name & ": Q-th promotion look-ahead timing mismatch"
            severity error;
    end procedure submit_duplex_and_wait_for_response;

    procedure consume_response(
        signal response_ready_signal : inout std_logic
    ) is
    begin
        wait until falling_edge(clk);
        assert response_valid = '1' and response_ready = '0'
            report "response must be valid before its retirement handshake"
            severity error;
        response_ready_signal <= '1';
        wait until rising_edge(clk);
        wait for 1 ns;
        assert response_valid = '0' and sample_ready = '1'
            report "response retirement did not return the core to ready"
            severity error;
        response_ready_signal <= '0';
    end procedure consume_response;
begin
    request_accept <= sample_valid and sample_ready;

    clock_generation : process
    begin
        while simulation_done = '0' loop
            wait for 5 ns;
            exit when simulation_done = '1';
            clk <= not clk;
        end loop;
        wait;
    end process clock_generation;

    u_avft_core : entity work.avft_core
        generic map (
            LANE_RESPONSE_TIMEOUT_CYCLES => LANE_RESPONSE_TIMEOUT_CYCLES,
            MISMATCH_PERSISTENCE         => MISMATCH_PERSISTENCE,
            STANDBY_QUALIFY_SAMPLES      => STANDBY_QUALIFY_SAMPLES
        )
        port map (
            clk                    => clk,
            rst_n                  => rst_n,
            sample_valid           => sample_valid,
            sample_ready           => sample_ready,
            sample_data            => sample_data,
            sample_sequence_id     => sample_sequence_id,
            captured_sample_data   => captured_sample_data,
            captured_sequence_id   => captured_sequence_id,
            replica_a_valid        => adapter_a_valid,
            replica_a_sequence_id  => adapter_a_sequence_id,
            replica_a_data         => adapter_a_data,
            replica_b_valid        => adapter_b_valid,
            replica_b_sequence_id  => adapter_b_sequence_id,
            replica_b_data         => adapter_b_data,
            replica_c_valid        => adapter_c_valid,
            replica_c_sequence_id  => adapter_c_sequence_id,
            replica_c_data         => adapter_c_data,
            replica_d_valid        => adapter_d_valid,
            replica_d_sequence_id  => adapter_d_sequence_id,
            replica_d_data         => adapter_d_data,
            response_valid         => response_valid,
            response_ready         => response_ready,
            response_sequence_id   => response_sequence_id,
            result_valid           => result_valid,
            result_data            => result_data,
            result_quality         => result_quality,
            diagnostic_event       => diagnostic_event,
            outlier_id_valid_out   => outlier_id_valid_out,
            outlier_id_out         => outlier_id_out,
            system_mode            => system_mode,
            active_replica_mask    => active_replica_mask,
            suspect_replica_mask   => suspect_replica_mask,
            isolated_replica_mask => isolated_replica_mask,
            standby_ready          => standby_ready
        );

    u_processing_replica_a : entity work.processing_replica
        generic map (CAL_OFFSET => CAL_OFFSET)
        port map (
            sample_data         => captured_sample_data,
            sample_sequence_id  => captured_sequence_id,
            replica_valid       => raw_a_valid,
            replica_sequence_id => raw_a_sequence_id,
            replica_data        => raw_a_data
        );

    u_processing_replica_b : entity work.processing_replica
        generic map (CAL_OFFSET => CAL_OFFSET)
        port map (
            sample_data         => captured_sample_data,
            sample_sequence_id  => captured_sequence_id,
            replica_valid       => raw_b_valid,
            replica_sequence_id => raw_b_sequence_id,
            replica_data        => raw_b_data
        );

    u_processing_replica_c : entity work.processing_replica
        generic map (CAL_OFFSET => CAL_OFFSET)
        port map (
            sample_data         => captured_sample_data,
            sample_sequence_id  => captured_sequence_id,
            replica_valid       => raw_c_valid,
            replica_sequence_id => raw_c_sequence_id,
            replica_data        => raw_c_data
        );

    u_processing_replica_d : entity work.processing_replica
        generic map (CAL_OFFSET => CAL_OFFSET)
        port map (
            sample_data         => captured_sample_data,
            sample_sequence_id  => captured_sequence_id,
            replica_valid       => raw_d_valid,
            replica_sequence_id => raw_d_sequence_id,
            replica_data        => raw_d_data
        );

    u_fault_adapter_a : entity work.tb_record_fault_adapter
        port map (
            clk                 => clk,
            rst_n               => rst_n,
            request_accept      => request_accept,
            raw_valid           => raw_a_valid,
            raw_sequence_id     => raw_a_sequence_id,
            raw_data            => raw_a_data,
            fault_enable        => fault_enable_a,
            fault_type          => fault_type_a,
            data_xor_mask       => data_xor_mask_a,
            sequence_xor_mask   => sequence_xor_mask_a,
            delay_cycles        => delay_cycles_a,
            adapted_valid       => adapter_a_valid,
            adapted_sequence_id => adapter_a_sequence_id,
            adapted_data        => adapter_a_data
        );

    u_fault_adapter_b : entity work.tb_record_fault_adapter
        port map (
            clk                 => clk,
            rst_n               => rst_n,
            request_accept      => request_accept,
            raw_valid           => raw_b_valid,
            raw_sequence_id     => raw_b_sequence_id,
            raw_data            => raw_b_data,
            fault_enable        => fault_enable_b,
            fault_type          => fault_type_b,
            data_xor_mask       => data_xor_mask_b,
            sequence_xor_mask   => sequence_xor_mask_b,
            delay_cycles        => delay_cycles_b,
            adapted_valid       => adapter_b_valid,
            adapted_sequence_id => adapter_b_sequence_id,
            adapted_data        => adapter_b_data
        );

    u_fault_adapter_c : entity work.tb_record_fault_adapter
        port map (
            clk                 => clk,
            rst_n               => rst_n,
            request_accept      => request_accept,
            raw_valid           => raw_c_valid,
            raw_sequence_id     => raw_c_sequence_id,
            raw_data            => raw_c_data,
            fault_enable        => fault_enable_c,
            fault_type          => fault_type_c,
            data_xor_mask       => data_xor_mask_c,
            sequence_xor_mask   => sequence_xor_mask_c,
            delay_cycles        => delay_cycles_c,
            adapted_valid       => adapter_c_valid,
            adapted_sequence_id => adapter_c_sequence_id,
            adapted_data        => adapter_c_data
        );

    u_fault_adapter_d : entity work.tb_record_fault_adapter
        port map (
            clk                 => clk,
            rst_n               => rst_n,
            request_accept      => request_accept,
            raw_valid           => raw_d_valid,
            raw_sequence_id     => raw_d_sequence_id,
            raw_data            => raw_d_data,
            fault_enable        => fault_enable_d,
            fault_type          => fault_type_d,
            data_xor_mask       => data_xor_mask_d,
            sequence_xor_mask   => sequence_xor_mask_d,
            delay_cycles        => delay_cycles_d,
            adapted_valid       => adapter_d_valid,
            adapted_sequence_id => adapter_d_sequence_id,
            adapted_data        => adapter_d_data
        );

    stimulus : process
        variable mode_ready           : boolean;
        variable response_seen        : boolean;
        variable expected_data        : std_logic_vector(15 downto 0);
        variable saved_sequence_id    : std_logic_vector(15 downto 0);
        variable saved_result_valid   : std_logic;
        variable saved_result_data    : std_logic_vector(15 downto 0);
        variable saved_result_quality : result_quality_t;
        variable saved_diagnostic     : std_logic;
        variable saved_outlier_valid  : std_logic;
        variable saved_outlier_id     : std_logic_vector(1 downto 0);
        variable accepted_count       : natural := 0;
        variable completed_count      : natural := 0;
        variable persistent_sequence_id : unsigned(15 downto 0);
    begin
        assert MISMATCH_PERSISTENCE >= 2
            report "Transient and pre-threshold outlier tests require MISMATCH_PERSISTENCE >= 2"
            severity failure;
        assert STANDBY_QUALIFY_SAMPLES >= 2
            report "Qualification-reset integration tests require STANDBY_QUALIFY_SAMPLES >= 2"
            severity failure;

        -- Phase A: reset and initialization.
        rst_n <= '0';
        sample_valid <= '0';
        response_ready <= '0';
        sample_data <= (others => '0');
        sample_sequence_id <= (others => '0');

        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= (others => '0');
        sequence_xor_mask_a <= (others => '0');
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= (others => '0');
        sequence_xor_mask_b <= (others => '0');
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= (others => '0');
        sequence_xor_mask_c <= (others => '0');
        delay_cycles_c <= 0;
        fault_enable_d <= '0';
        fault_type_d <= "00";
        data_xor_mask_d <= (others => '0');
        sequence_xor_mask_d <= (others => '0');
        delay_cycles_d <= 0;

        wait until rising_edge(clk);
        wait for 1 ns;
        assert sample_ready = '0'
            report "sample_ready must be low during reset"
            severity error;
        assert captured_sample_data = x"0000" and
               captured_sequence_id = x"0000"
            report "captured request outputs were not reset to zero"
            severity error;
        assert response_valid = '0' and
               response_sequence_id = x"0000" and
               result_valid = '0' and
               result_data = x"0000"
            report "response state was not cleared by reset"
            severity error;
        assert result_quality = RESULT_QUALITY_NOMINAL and
               diagnostic_event = '0' and
               outlier_id_valid_out = '0' and
               outlier_id_out = REPLICA_A_ID
            report "response diagnostics or quality were not reset"
            severity error;
        assert system_mode = MODE_INITIALISING and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000" and
               standby_ready = '0'
            report "system status did not reset to the initial configuration"
            severity error;

        wait until falling_edge(clk);
        rst_n <= '1';
        mode_ready := false;
        for wait_cycle in 1 to 3 loop
            wait until rising_edge(clk);
            wait for 1 ns;
            if system_mode = MODE_TRIPLEX_NOMINAL then
                mode_ready := true;
                exit;
            end if;
        end loop;
        assert mode_ready
            report "system_mode did not reach TRIPLEX_NOMINAL after reset release"
            severity error;
        assert active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000"
            report "initial triplex masks are incorrect"
            severity error;
        assert standby_ready = '0'
            report "standby_ready must be low in initial triplex"
            severity error;

        -- Phase B: one nominal end-to-end transaction.
        wait until falling_edge(clk);
        assert sample_ready = '1'
            report "producer is not ready before nominal request"
            severity error;
        sample_data <= x"FFF8";
        sample_sequence_id <= x"3A71";
        sample_valid <= '1';
        wait until rising_edge(clk);
        wait for 1 ns;
        accepted_count := accepted_count + 1;
        assert captured_sample_data = x"FFF8" and
               captured_sequence_id = x"3A71"
            report "accepted request was not captured correctly"
            severity error;
        assert sample_ready = '0'
            report "sample_ready remained high with a transaction outstanding"
            severity error;
        sample_valid <= '0';

        expected_data := golden_result(x"FFF8", CAL_OFFSET);
        response_seen := false;
        for response_wait_cycle in 1 to LANE_RESPONSE_TIMEOUT_CYCLES + 2 loop
            wait until rising_edge(clk);
            wait for 1 ns;
            if response_valid = '1' then
                response_seen := true;
                exit;
            end if;
        end loop;
        assert response_seen
            report "timed out waiting for the nominal response"
            severity error;

        completed_count := completed_count + 1;
        assert accepted_count = completed_count
            report "nominal response scoreboard count does not match accepted requests"
            severity error;
        assert response_ready = '0'
            report "response_ready must remain low while checking the response"
            severity error;
        assert result_valid = '1'
            report "nominal response result_valid must be high"
            severity error;
        assert response_sequence_id = x"3A71"
            report "response sequence ID does not match the request"
            severity error;
        assert result_data = expected_data
            report "nominal result differs from the independent golden calculation"
            severity error;
        assert result_quality = RESULT_QUALITY_NOMINAL
            report "nominal response quality is not NOMINAL"
            severity error;
        assert diagnostic_event = '0' and
               outlier_id_valid_out = '0'
            report "nominal response unexpectedly reported diagnostics"
            severity error;
        assert system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000" and
               standby_ready = '0'
            report "nominal transaction changed system mode, masks, or standby_ready"
            severity error;
        assert sample_ready = '0'
            report "sample_ready must remain low while the response is outstanding"
            severity error;

        saved_sequence_id := response_sequence_id;
        saved_result_valid := result_valid;
        saved_result_data := result_data;
        saved_result_quality := result_quality;
        saved_diagnostic := diagnostic_event;
        saved_outlier_valid := outlier_id_valid_out;
        saved_outlier_id := outlier_id_out;

        -- Phase C: response backpressure and later retirement handshake.
        for held_cycle in 1 to 2 loop
            wait until rising_edge(clk);
            wait for 1 ns;
            assert response_valid = '1' and
                   response_sequence_id = saved_sequence_id and
                   result_valid = saved_result_valid and
                   result_data = saved_result_data and
                   result_quality = saved_result_quality and
                   diagnostic_event = saved_diagnostic and
                   outlier_id_valid_out = saved_outlier_valid and
                   outlier_id_out = saved_outlier_id
                report "response fields changed during backpressure"
                severity error;
            assert sample_ready = '0' and response_ready = '0'
                report "handshake outputs changed during response backpressure"
                severity error;
        end loop;

        wait until falling_edge(clk);
        response_ready <= '1';
        wait until rising_edge(clk);
        wait for 1 ns;
        assert response_valid = '0'
            report "response_valid did not clear after response consumption"
            severity error;
        assert sample_ready = '1'
            report "transaction controller did not return to an available state"
            severity error;
        response_ready <= '0';
        assert accepted_count = completed_count
            report "nominal integration test did not retire exactly one response"
            severity error;

        -- Phase D: one transient A outlier, followed by a clean recovery transaction.
        assert system_mode = MODE_TRIPLEX_NOMINAL
            report "transient outlier test must begin in TRIPLEX_NOMINAL"
            severity error;
        submit_and_wait_for_response(
            "transient A outlier",
            x"0100",
            x"3A72",
            true,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_a,
            fault_type_a,
            data_xor_mask_a,
            sequence_xor_mask_a,
            delay_cycles_a
        );
        check_response(
            "transient A outlier",
            x"3A72",
            golden_result(x"0100", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '1',
            '1',
            REPLICA_A_ID,
            MODE_TRIPLEX_SUSPECT,
            "0111",
            "0001",
            "0000"
        );
        consume_response(response_ready);

        submit_and_wait_for_response(
            "clean recovery after transient A outlier",
            x"2345",
            x"3A73",
            false,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_a,
            fault_type_a,
            data_xor_mask_a,
            sequence_xor_mask_a,
            delay_cycles_a
        );
        check_response(
            "clean recovery after transient A outlier",
            x"3A73",
            golden_result(x"2345", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '0',
            '0',
            REPLICA_A_ID,
            MODE_TRIPLEX_NOMINAL,
            "0111",
            "0000",
            "0000"
        );
        consume_response(response_ready);

        -- Phase E: consecutive A outliers through the configured M-th isolation close.
        assert system_mode = MODE_TRIPLEX_NOMINAL
            report "persistent outlier test must begin in TRIPLEX_NOMINAL"
            severity error;
        persistent_sequence_id := to_unsigned(16#3A74#, 16);
        submit_and_wait_for_response(
            "first persistent A outlier",
            x"3000",
            std_logic_vector(persistent_sequence_id),
            true,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_a,
            fault_type_a,
            data_xor_mask_a,
            sequence_xor_mask_a,
            delay_cycles_a
        );
        check_response(
            "first persistent A outlier",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"3000", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '1',
            '1',
            REPLICA_A_ID,
            MODE_TRIPLEX_SUSPECT,
            "0111",
            "0001",
            "0000"
        );
        consume_response(response_ready);

        for mismatch_index in 2 to MISMATCH_PERSISTENCE - 1 loop
            persistent_sequence_id :=
                persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
            submit_and_wait_for_response(
                "persistent A outlier before threshold",
                x"3000",
                std_logic_vector(persistent_sequence_id),
                true,
                sample_data,
                sample_sequence_id,
                sample_valid,
                fault_enable_a,
                fault_type_a,
                data_xor_mask_a,
                sequence_xor_mask_a,
                delay_cycles_a
            );
            check_response(
                "persistent A outlier before threshold",
                std_logic_vector(persistent_sequence_id),
                golden_result(x"3000", CAL_OFFSET),
                RESULT_QUALITY_NOMINAL,
                '1',
                '1',
                REPLICA_A_ID,
                MODE_TRIPLEX_SUSPECT,
                "0111",
                "0001",
                "0000"
            );
            consume_response(response_ready);
        end loop;

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_and_wait_for_response(
            "M-th persistent A outlier",
            x"3000",
            std_logic_vector(persistent_sequence_id),
            true,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_a,
            fault_type_a,
            data_xor_mask_a,
            sequence_xor_mask_a,
            delay_cycles_a
        );
        check_response(
            "M-th persistent A outlier",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"3000", CAL_OFFSET),
            RESULT_QUALITY_DEGRADED,
            '1',
            '1',
            REPLICA_A_ID,
            MODE_DEGRADED_DUPLEX,
            "0110",
            "0000",
            "0001"
        );
        consume_response(response_ready);

        -- Phase F: exercise degraded duplex voting with D suppressed on every request.
        assert system_mode = MODE_DEGRADED_DUPLEX and
               active_replica_mask = "0110" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0001" and
               standby_ready = '0'
            report "degraded duplex tests did not begin with A isolated"
            severity error;

        wait until falling_edge(clk);
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= (others => '0');
        sequence_xor_mask_a <= (others => '0');
        delay_cycles_a <= 0;

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_duplex_and_wait_for_response(
            "degraded B/C agreement",
            x"5000",
            std_logic_vector(persistent_sequence_id),
            false,
            true,
            false,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_b,
            fault_type_b,
            data_xor_mask_b,
            sequence_xor_mask_b,
            delay_cycles_b,
            fault_enable_d,
            fault_type_d,
            data_xor_mask_d,
            sequence_xor_mask_d,
            delay_cycles_d
        );
        -- The response uses the pre-edge degraded mode; management enters
        -- SPARE_QUALIFYING after this first post-isolation close.
        check_response(
            "degraded B/C agreement",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"5000", CAL_OFFSET),
            RESULT_QUALITY_DEGRADED,
            '0',
            '0',
            "00",
            MODE_SPARE_QUALIFYING,
            "0110",
            "0000",
            "0001"
        );
        consume_response(response_ready);

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_duplex_and_wait_for_response(
            "degraded B/C disagreement",
            x"6000",
            std_logic_vector(persistent_sequence_id),
            true,
            true,
            false,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_b,
            fault_type_b,
            data_xor_mask_b,
            sequence_xor_mask_b,
            delay_cycles_b,
            fault_enable_d,
            fault_type_d,
            data_xor_mask_d,
            sequence_xor_mask_d,
            delay_cycles_d
        );
        check_invalid_response(
            "degraded B/C disagreement",
            std_logic_vector(persistent_sequence_id),
            '1',
            MODE_SPARE_QUALIFYING,
            "0110",
            "0000",
            "0001"
        );
        consume_response(response_ready);

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_duplex_and_wait_for_response(
            "degraded B/C agreement restored",
            x"7000",
            std_logic_vector(persistent_sequence_id),
            false,
            true,
            false,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_b,
            fault_type_b,
            data_xor_mask_b,
            sequence_xor_mask_b,
            delay_cycles_b,
            fault_enable_d,
            fault_type_d,
            data_xor_mask_d,
            sequence_xor_mask_d,
            delay_cycles_d
        );
        check_response(
            "degraded B/C agreement restored",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"7000", CAL_OFFSET),
            RESULT_QUALITY_DEGRADED,
            '0',
            '0',
            "00",
            MODE_SPARE_QUALIFYING,
            "0110",
            "0000",
            "0001"
        );
        consume_response(response_ready);

        -- Phase G: qualification progress, reset on failure, and requalification.
        assert system_mode = MODE_SPARE_QUALIFYING and
               active_replica_mask = "0110" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0001" and
               standby_ready = '0'
            report "qualification campaign did not start in the expected state"
            severity error;

        for qualification_index in 1 to STANDBY_QUALIFY_SAMPLES - 1 loop
            persistent_sequence_id :=
                persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
            submit_duplex_and_wait_for_response(
                "initial standby qualification progress",
                x"8000",
                std_logic_vector(persistent_sequence_id),
                false,
                false,
                false,
                sample_data,
                sample_sequence_id,
                sample_valid,
                fault_enable_b,
                fault_type_b,
                data_xor_mask_b,
                sequence_xor_mask_b,
                delay_cycles_b,
                fault_enable_d,
                fault_type_d,
                data_xor_mask_d,
                sequence_xor_mask_d,
                delay_cycles_d
            );
            check_response(
                "initial standby qualification progress",
                std_logic_vector(persistent_sequence_id),
                golden_result(x"8000", CAL_OFFSET),
                RESULT_QUALITY_DEGRADED,
                '0',
                '0',
                "00",
                MODE_SPARE_QUALIFYING,
                "0110",
                "0000",
                "0001"
            );
            consume_response(response_ready);

            if qualification_index < STANDBY_QUALIFY_SAMPLES - 1 then
                wait_qualification_idle_gap;
            end if;
        end loop;

        assert system_mode = MODE_SPARE_QUALIFYING and
               active_replica_mask = "0110" and
               isolated_replica_mask = "0001" and
               standby_ready = '0'
            report "Q-1 initial qualifying transactions promoted D prematurely"
            severity error;
        wait_qualification_idle_gap;

        -- A B/C disagreement is invalid in duplex and resets the qualifier streak.
        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_duplex_and_wait_for_response(
            "qualification reset by B/C disagreement",
            x"9000",
            std_logic_vector(persistent_sequence_id),
            true,
            false,
            false,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_b,
            fault_type_b,
            data_xor_mask_b,
            sequence_xor_mask_b,
            delay_cycles_b,
            fault_enable_d,
            fault_type_d,
            data_xor_mask_d,
            sequence_xor_mask_d,
            delay_cycles_d
        );
        check_invalid_response(
            "qualification reset by B/C disagreement",
            std_logic_vector(persistent_sequence_id),
            '1',
            MODE_SPARE_QUALIFYING,
            "0110",
            "0000",
            "0001"
        );
        consume_response(response_ready);

        -- Rebuild a fresh Q-1 streak after the failed transaction.
        for qualification_index in 1 to STANDBY_QUALIFY_SAMPLES - 1 loop
            persistent_sequence_id :=
                persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
            submit_duplex_and_wait_for_response(
                "requalification progress after failure",
                x"A000",
                std_logic_vector(persistent_sequence_id),
                false,
                false,
                false,
                sample_data,
                sample_sequence_id,
                sample_valid,
                fault_enable_b,
                fault_type_b,
                data_xor_mask_b,
                sequence_xor_mask_b,
                delay_cycles_b,
                fault_enable_d,
                fault_type_d,
                data_xor_mask_d,
                sequence_xor_mask_d,
                delay_cycles_d
            );
            check_response(
                "requalification progress after failure",
                std_logic_vector(persistent_sequence_id),
                golden_result(x"A000", CAL_OFFSET),
                RESULT_QUALITY_DEGRADED,
                '0',
                '0',
                "00",
                MODE_SPARE_QUALIFYING,
                "0110",
                "0000",
                "0001"
            );
            consume_response(response_ready);

            if qualification_index < STANDBY_QUALIFY_SAMPLES - 1 then
                wait_qualification_idle_gap;
            end if;
        end loop;

        assert system_mode = MODE_SPARE_QUALIFYING and
               active_replica_mask = "0110" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0001" and
               standby_ready = '0'
            report "Q-1 post-failure qualifying transactions promoted D prematurely"
            severity error;
        wait_qualification_idle_gap;

        -- The Q-th matching close promotes D, but its captured response is degraded.
        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_duplex_and_wait_for_response(
            "Q-th standby qualification promotion",
            x"B000",
            std_logic_vector(persistent_sequence_id),
            false,
            false,
            true,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_b,
            fault_type_b,
            data_xor_mask_b,
            sequence_xor_mask_b,
            delay_cycles_b,
            fault_enable_d,
            fault_type_d,
            data_xor_mask_d,
            sequence_xor_mask_d,
            delay_cycles_d
        );
        check_response(
            "Q-th standby qualification promotion",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"B000", CAL_OFFSET),
            RESULT_QUALITY_DEGRADED,
            '1',
            '0',
            "00",
            MODE_TRIPLEX_RECOVERED,
            "1110",
            "0000",
            "0001"
        );
        consume_response(response_ready);

        -- Phase H: recovered-triplex operation after D replaces isolated A.
        assert system_mode = MODE_TRIPLEX_RECOVERED and
               active_replica_mask = "1110" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0001"
            report "recovered-triplex tests did not begin with D promoted"
            severity error;

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_duplex_and_wait_for_response(
            "recovered-triplex unanimous agreement",
            x"C000",
            std_logic_vector(persistent_sequence_id),
            false,
            false,
            false,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_b,
            fault_type_b,
            data_xor_mask_b,
            sequence_xor_mask_b,
            delay_cycles_b,
            fault_enable_d,
            fault_type_d,
            data_xor_mask_d,
            sequence_xor_mask_d,
            delay_cycles_d
        );
        check_response(
            "recovered-triplex unanimous agreement",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"C000", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '0',
            '0',
            "00",
            MODE_TRIPLEX_RECOVERED,
            "1110",
            "0000",
            "0001"
        );
        consume_response(response_ready);

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_duplex_and_wait_for_response(
            "recovered-triplex B outlier",
            x"D000",
            std_logic_vector(persistent_sequence_id),
            true,
            false,
            false,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_b,
            fault_type_b,
            data_xor_mask_b,
            sequence_xor_mask_b,
            delay_cycles_b,
            fault_enable_d,
            fault_type_d,
            data_xor_mask_d,
            sequence_xor_mask_d,
            delay_cycles_d
        );
        -- Current RTL classifies this valid recovered result as NOMINAL;
        -- the separate recovered-quality policy decision remains open.
        check_response(
            "recovered-triplex B outlier",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"D000", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '1',
            '1',
            REPLICA_B_ID,
            MODE_TRIPLEX_RECOVERED,
            "1110",
            "0000",
            "0001"
        );
        check_recovered_b_outlier_records(
            std_logic_vector(persistent_sequence_id),
            golden_result(x"D000", CAL_OFFSET)
        );
        consume_response(response_ready);

        for outlier_transaction_index in 1 to MISMATCH_PERSISTENCE loop
            persistent_sequence_id :=
                persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
            submit_duplex_and_wait_for_response(
                "recovered-triplex repeated B outlier",
                x"E000",
                std_logic_vector(persistent_sequence_id),
                true,
                false,
                false,
                sample_data,
                sample_sequence_id,
                sample_valid,
                fault_enable_b,
                fault_type_b,
                data_xor_mask_b,
                sequence_xor_mask_b,
                delay_cycles_b,
                fault_enable_d,
                fault_type_d,
                data_xor_mask_d,
                sequence_xor_mask_d,
                delay_cycles_d
            );
            check_response(
                "recovered-triplex repeated B outlier",
                std_logic_vector(persistent_sequence_id),
                golden_result(x"E000", CAL_OFFSET),
                RESULT_QUALITY_NOMINAL,
                '1',
                '1',
                REPLICA_B_ID,
                MODE_TRIPLEX_RECOVERED,
                "1110",
                "0000",
                "0001"
            );
            check_recovered_b_outlier_records(
                std_logic_vector(persistent_sequence_id),
                golden_result(x"E000", CAL_OFFSET)
            );
            consume_response(response_ready);
        end loop;

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_duplex_and_wait_for_response(
            "recovered-triplex unanimous operation restored",
            x"F000",
            std_logic_vector(persistent_sequence_id),
            false,
            false,
            false,
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_b,
            fault_type_b,
            data_xor_mask_b,
            sequence_xor_mask_b,
            delay_cycles_b,
            fault_enable_d,
            fault_type_d,
            data_xor_mask_d,
            sequence_xor_mask_d,
            delay_cycles_d
        );
        check_response(
            "recovered-triplex unanimous operation restored",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"F000", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '0',
            '0',
            "00",
            MODE_TRIPLEX_RECOVERED,
            "1110",
            "0000",
            "0001"
        );
        consume_response(response_ready);

        report "AVFT CORE PHASE 1 AND 3.4.3.2-3.4.3.5 INTEGRATION TESTS PASSED"
            severity note;
        simulation_done <= '1';
        wait;
    end process stimulus;
end architecture test;
