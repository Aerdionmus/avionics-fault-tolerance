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

    function triplex_outlier_quality(
        prior_outlier_count : natural
    ) return result_quality_t is
    begin
        if prior_outlier_count >= MISMATCH_PERSISTENCE - 1 then
            return RESULT_QUALITY_DEGRADED;
        end if;
        return RESULT_QUALITY_NOMINAL;
    end function triplex_outlier_quality;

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

    procedure check_reset_public_state(scenario_name : in string) is
    begin
        assert response_valid = '0' and
               response_sequence_id = x"0000" and
               result_valid = '0' and
               result_data = x"0000" and
               result_quality = RESULT_QUALITY_NOMINAL
            report scenario_name & ": response fields did not reset"
            severity error;
        assert diagnostic_event = '0' and
               outlier_id_valid_out = '0' and
               outlier_id_out = "00"
            report scenario_name & ": diagnostic outputs did not reset"
            severity error;
        assert captured_sample_data = x"0000" and
               captured_sequence_id = x"0000"
            report scenario_name & ": captured request fields did not reset"
            severity error;
        assert system_mode = MODE_INITIALISING and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000" and
               standby_ready = '0' and
               sample_ready = '0'
            report scenario_name & ": system status did not reset"
            severity error;
    end procedure check_reset_public_state;

    procedure wait_for_nominal_after_reset(scenario_name : in string) is
        variable mode_ready : boolean;
    begin
        mode_ready := false;
        for reset_wait_cycle in 1 to 5 loop
            wait until rising_edge(clk);
            wait for 1 ns;
            assert response_valid = '0' and
                   response_sequence_id = x"0000" and
                   result_valid = '0' and
                   result_data = x"0000" and
                   result_quality = RESULT_QUALITY_NOMINAL and
                   diagnostic_event = '0' and
                   outlier_id_valid_out = '0' and
                   outlier_id_out = "00"
                report scenario_name & ": a pre-reset response reappeared"
                severity error;
            if system_mode = MODE_TRIPLEX_NOMINAL and sample_ready = '1' then
                mode_ready := true;
                exit;
            end if;
        end loop;
        assert mode_ready
            report scenario_name & ": mode or producer readiness did not recover"
            severity error;
    end procedure wait_for_nominal_after_reset;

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

    procedure submit_initial_profile_and_wait(
        scenario_name : in string;
        sample_value : in std_logic_vector(15 downto 0);
        sequence_value : in std_logic_vector(15 downto 0);
        a_fault_enable_value : in std_logic;
        a_fault_type_value : in std_logic_vector(1 downto 0);
        a_data_xor_mask_value : in std_logic_vector(15 downto 0);
        a_sequence_xor_mask_value : in std_logic_vector(15 downto 0);
        a_delay_cycles_value : in natural;
        expect_a_late : in boolean;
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

        fault_enable_a_signal <= a_fault_enable_value;
        fault_type_a_signal <= a_fault_type_value;
        data_xor_mask_a_signal <= a_data_xor_mask_value;
        sequence_xor_mask_a_signal <= a_sequence_xor_mask_value;
        delay_cycles_a_signal <= a_delay_cycles_value;
        sample_data_signal <= sample_value;
        sample_sequence_id_signal <= sequence_value;
        sample_valid_signal <= '1';
        wait for 1 ns;
        assert fault_enable_a_signal = a_fault_enable_value and
               fault_type_a_signal = a_fault_type_value and
               data_xor_mask_a_signal = a_data_xor_mask_value and
               sequence_xor_mask_a_signal = a_sequence_xor_mask_value and
               delay_cycles_a_signal = a_delay_cycles_value
            report scenario_name & ": A fault profile was not set before acceptance"
            severity error;
        if expect_a_late then
            assert a_fault_enable_value = '0' and
                   a_fault_type_value = "00" and
                   a_delay_cycles_value = LANE_RESPONSE_TIMEOUT_CYCLES
                report scenario_name & ": late A profile does not use D=W"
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
        if expect_a_late then
            assert adapter_a_valid = '0'
                report scenario_name & ": delayed A was valid before the close boundary"
                severity error;
        end if;
        sample_valid_signal <= '0';

        response_seen := false;
        for response_wait_cycle in 1 to LANE_RESPONSE_TIMEOUT_CYCLES + 2 loop
            wait until falling_edge(clk);
            if expect_a_late and
               response_wait_cycle <= LANE_RESPONSE_TIMEOUT_CYCLES then
                assert adapter_a_valid = '0'
                    report scenario_name & ": A became valid before its delayed close"
                    severity error;
            end if;

            wait until rising_edge(clk);
            wait for 1 ns;
            if response_valid = '1' then
                response_seen := true;
                if expect_a_late then
                    assert adapter_a_valid = '1' and
                           adapter_a_sequence_id = sequence_value and
                           adapter_a_data = golden_result(sample_value, CAL_OFFSET)
                        report scenario_name & ": A did not return valid after the close edge"
                        severity error;
                end if;
                exit;
            end if;
        end loop;
        assert response_seen
            report scenario_name & ": timed out waiting for response_valid"
            severity error;
    end procedure submit_initial_profile_and_wait;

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

    procedure submit_b_profile_and_wait(
        scenario_name : in string;
        sample_value : in std_logic_vector(15 downto 0);
        sequence_value : in std_logic_vector(15 downto 0);
        b_fault_enable_value : in std_logic;
        b_fault_type_value : in std_logic_vector(1 downto 0);
        b_data_xor_mask_value : in std_logic_vector(15 downto 0);
        b_sequence_xor_mask_value : in std_logic_vector(15 downto 0);
        b_delay_cycles_value : in natural;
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
    begin
        wait until falling_edge(clk);
        assert sample_ready = '1' and response_valid = '0'
            report scenario_name & ": core was not ready for a new request"
            severity error;

        fault_enable_b_signal <= b_fault_enable_value;
        fault_type_b_signal <= b_fault_type_value;
        data_xor_mask_b_signal <= b_data_xor_mask_value;
        sequence_xor_mask_b_signal <= b_sequence_xor_mask_value;
        delay_cycles_b_signal <= b_delay_cycles_value;
        fault_enable_d_signal <= '0';
        fault_type_d_signal <= "00";
        data_xor_mask_d_signal <= (others => '0');
        sequence_xor_mask_d_signal <= (others => '0');
        delay_cycles_d_signal <= 0;
        sample_data_signal <= sample_value;
        sample_sequence_id_signal <= sequence_value;
        sample_valid_signal <= '1';
        wait for 1 ns;
        assert fault_enable_b_signal = b_fault_enable_value and
               fault_type_b_signal = b_fault_type_value and
               data_xor_mask_b_signal = b_data_xor_mask_value and
               sequence_xor_mask_b_signal = b_sequence_xor_mask_value and
               delay_cycles_b_signal = b_delay_cycles_value
            report scenario_name & ": B fault profile was not set before acceptance"
            severity error;
        assert fault_enable_d_signal = '0' and
               fault_type_d_signal = "00" and
               delay_cycles_d_signal = 0
            report scenario_name & ": D was not configured for normal operation"
            severity error;

        wait until rising_edge(clk);
        wait for 1 ns;
        assert captured_sample_data = sample_value and
               captured_sequence_id = sequence_value
            report scenario_name & ": producer request was not captured"
            severity error;
        assert sample_ready = '0'
            report scenario_name & ": sample_ready remained high after acceptance"
            severity error;
        if b_fault_enable_value = '1' and b_fault_type_value = "10" then
            assert adapter_b_valid = '0'
                report scenario_name & ": B suppression did not force adapted_valid low"
                severity error;
        else
            assert adapter_b_valid = '1'
                report scenario_name & ": B record was unexpectedly invalid"
                severity error;
        end if;
        if b_fault_enable_value = '1' and b_fault_type_value = "11" then
            assert adapter_b_sequence_id /= sequence_value
                report scenario_name & ": B stale-sequence profile did not alter its sequence"
                severity error;
        end if;
        assert adapter_d_valid = '1' and
               adapter_d_sequence_id = sequence_value
            report scenario_name & ": normal D record was not current and valid"
            severity error;
        sample_valid_signal <= '0';

        response_seen := false;
        for response_wait_cycle in 1 to LANE_RESPONSE_TIMEOUT_CYCLES + 2 loop
            wait until falling_edge(clk);
            assert standby_ready = '0'
                report scenario_name & ": unexpected standby promotion look-ahead"
                severity error;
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
    end procedure submit_b_profile_and_wait;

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

    procedure submit_initial_triplex_b_c_profile_and_wait(
        scenario_name : in string;
        sample_value : in std_logic_vector(15 downto 0);
        sequence_value : in std_logic_vector(15 downto 0);
        outlier_replica_id : in std_logic_vector(1 downto 0);
        signal sample_data_signal : inout std_logic_vector(15 downto 0);
        signal sample_sequence_id_signal : inout std_logic_vector(15 downto 0);
        signal sample_valid_signal : inout std_logic;
        signal fault_enable_b_signal : inout std_logic;
        signal fault_type_b_signal : inout std_logic_vector(1 downto 0);
        signal data_xor_mask_b_signal : inout std_logic_vector(15 downto 0);
        signal sequence_xor_mask_b_signal : inout std_logic_vector(15 downto 0);
        signal delay_cycles_b_signal : inout natural range 0 to 255;
        signal fault_enable_c_signal : inout std_logic;
        signal fault_type_c_signal : inout std_logic_vector(1 downto 0);
        signal data_xor_mask_c_signal : inout std_logic_vector(15 downto 0);
        signal sequence_xor_mask_c_signal : inout std_logic_vector(15 downto 0);
        signal delay_cycles_c_signal : inout natural range 0 to 255
    ) is
        variable expected_data : std_logic_vector(15 downto 0);
        variable response_seen : boolean;
    begin
        wait until falling_edge(clk);
        assert sample_valid_signal = '0' and sample_ready = '1' and
               response_valid = '0' and response_ready = '0'
            report scenario_name & ": core was not ready for a new request"
            severity error;

        fault_enable_b_signal <= '0';
        fault_type_b_signal <= "00";
        data_xor_mask_b_signal <= x"0000";
        sequence_xor_mask_b_signal <= x"0000";
        delay_cycles_b_signal <= 0;
        fault_enable_c_signal <= '0';
        fault_type_c_signal <= "00";
        data_xor_mask_c_signal <= x"0000";
        sequence_xor_mask_c_signal <= x"0000";
        delay_cycles_c_signal <= 0;

        if outlier_replica_id = REPLICA_B_ID then
            fault_enable_b_signal <= '1';
            fault_type_b_signal <= "01";
            data_xor_mask_b_signal <= x"0001";
        elsif outlier_replica_id = REPLICA_C_ID then
            fault_enable_c_signal <= '1';
            fault_type_c_signal <= "01";
            data_xor_mask_c_signal <= x"0001";
        elsif outlier_replica_id /= "00" then
            assert false
                report scenario_name & ": unsupported outlier replica ID"
                severity failure;
        end if;

        sample_data_signal <= sample_value;
        sample_sequence_id_signal <= sequence_value;
        sample_valid_signal <= '1';
        wait for 1 ns;
        assert request_accept = '1' and
               fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0
            report scenario_name & ": A or D was not configured normally"
            severity error;

        if outlier_replica_id = REPLICA_B_ID then
            assert fault_enable_b_signal = '1' and fault_type_b_signal = "01" and
                   data_xor_mask_b_signal = x"0001" and sequence_xor_mask_b_signal = x"0000" and
                   delay_cycles_b_signal = 0 and
                   fault_enable_c_signal = '0' and fault_type_c_signal = "00" and
                   data_xor_mask_c_signal = x"0000" and sequence_xor_mask_c_signal = x"0000" and
                   delay_cycles_c_signal = 0
                report scenario_name & ": B-only corruption profile was not configured"
                severity error;
        elsif outlier_replica_id = REPLICA_C_ID then
            assert fault_enable_b_signal = '0' and fault_type_b_signal = "00" and
                   data_xor_mask_b_signal = x"0000" and sequence_xor_mask_b_signal = x"0000" and
                   delay_cycles_b_signal = 0 and
                   fault_enable_c_signal = '1' and fault_type_c_signal = "01" and
                   data_xor_mask_c_signal = x"0001" and sequence_xor_mask_c_signal = x"0000" and
                   delay_cycles_c_signal = 0
                report scenario_name & ": C-only corruption profile was not configured"
                severity error;
        else
            assert fault_enable_b_signal = '0' and fault_type_b_signal = "00" and
                   data_xor_mask_b_signal = x"0000" and sequence_xor_mask_b_signal = x"0000" and
                   delay_cycles_b_signal = 0 and
                   fault_enable_c_signal = '0' and fault_type_c_signal = "00" and
                   data_xor_mask_c_signal = x"0000" and sequence_xor_mask_c_signal = x"0000" and
                   delay_cycles_c_signal = 0
                report scenario_name & ": B/C normal profiles were not configured"
                severity error;
        end if;

        wait until rising_edge(clk);
        wait for 1 ns;
        assert captured_sample_data = sample_value and
               captured_sequence_id = sequence_value and
               sample_ready = '0'
            report scenario_name & ": request was not accepted"
            severity error;
        sample_valid_signal <= '0';

        expected_data := golden_result(sample_value, CAL_OFFSET);
        assert adapter_a_valid = '1' and
               adapter_b_valid = '1' and
               adapter_c_valid = '1' and
               adapter_d_valid = '1' and
               adapter_a_sequence_id = sequence_value and
               adapter_b_sequence_id = sequence_value and
               adapter_c_sequence_id = sequence_value and
               adapter_d_sequence_id = sequence_value
            report scenario_name & ": A/B/C records were not valid for the request before close"
            severity error;
        assert adapter_a_data = expected_data and
               adapter_d_data = expected_data
            report scenario_name & ": normal A or standby D did not provide the golden result"
            severity error;

        if outlier_replica_id = REPLICA_B_ID then
            assert adapter_b_data = (expected_data xor x"0001") and
                   adapter_c_data = expected_data
                report scenario_name & ": B was not the unique outlier before close"
                severity error;
        elsif outlier_replica_id = REPLICA_C_ID then
            assert adapter_b_data = expected_data and
                   adapter_c_data = (expected_data xor x"0001")
                report scenario_name & ": C was not the unique outlier before close"
                severity error;
        else
            assert adapter_b_data = expected_data and
                   adapter_c_data = expected_data
                report scenario_name & ": surviving initial-triplex records did not agree"
                severity error;
        end if;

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
    end procedure submit_initial_triplex_b_c_profile_and_wait;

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

        -- Phase C.1: delayed, stale, and missing records in initial triplex.
        assert system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000"
            report "initial-triplex record tests did not begin from a clean state"
            severity error;

        -- Phase 4.1: all three active triplex records are valid but differ.
        wait until falling_edge(clk);
        assert system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000" and
               response_valid = '0' and
               response_ready = '0' and
               sample_valid = '0' and
               sample_ready = '1'
            report "all-different test did not begin from a clean triplex state"
            severity error;
        fault_enable_a <= '1';
        fault_type_a <= "01";
        data_xor_mask_a <= x"0001";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '1';
        fault_type_b <= "01";
        data_xor_mask_b <= x"0002";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '1';
        fault_type_c <= "01";
        data_xor_mask_c <= x"0004";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '0';
        fault_type_d <= "00";
        data_xor_mask_d <= x"0000";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        sample_data <= x"2468";
        sample_sequence_id <= x"4C01";
        sample_valid <= '1';
        wait for 1 ns;
        assert sample_valid = '1' and sample_ready = '1' and
               response_ready = '0' and
               request_accept = '1' and
               fault_enable_a = '1' and fault_type_a = "01" and
               data_xor_mask_a = x"0001" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_b = '1' and fault_type_b = "01" and
               data_xor_mask_b = x"0002" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '1' and fault_type_c = "01" and
               data_xor_mask_c = x"0004" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0
            report "all-different fault profiles were not configured before acceptance"
            severity error;

        wait until rising_edge(clk);
        wait for 1 ns;
        assert captured_sample_data = x"2468" and
               captured_sequence_id = x"4C01" and
               sample_ready = '0'
            report "all-different request was not accepted"
            severity error;
        sample_valid <= '0';
        assert response_valid = '0' and
               adapter_a_valid = '1' and
               adapter_b_valid = '1' and
               adapter_c_valid = '1' and
               adapter_a_sequence_id = x"4C01" and
               adapter_b_sequence_id = x"4C01" and
               adapter_c_sequence_id = x"4C01"
            report "all-different records were not valid for the current request before close"
            severity error;
        assert adapter_a_data = (golden_result(x"2468", CAL_OFFSET) xor x"0001") and
               adapter_b_data = (golden_result(x"2468", CAL_OFFSET) xor x"0002") and
               adapter_c_data = (golden_result(x"2468", CAL_OFFSET) xor x"0004") and
               adapter_a_data /= adapter_b_data and
               adapter_a_data /= adapter_c_data and
               adapter_b_data /= adapter_c_data
            report "A/B/C adapter records were not pairwise different as configured"
            severity error;
        assert adapter_d_valid = '1' and
               adapter_d_sequence_id = x"4C01" and
               adapter_d_data = golden_result(x"2468", CAL_OFFSET)
            report "normal D record was not available alongside initial triplex inputs"
            severity error;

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
            report "timed out waiting for the all-different triplex response"
            severity error;

        -- No pair is selected, so the Response Supervisor marks this invalid
        -- completed response as a diagnostic event without a unique outlier.
        check_invalid_response(
            "initial triplex all-different records",
            x"4C01",
            '1',
            MODE_TRIPLEX_NOMINAL,
            "0111",
            "0000",
            "0000"
        );
        assert outlier_id_out = "00"
            report "all-different response reported a non-default outlier ID"
            severity error;
        consume_response(response_ready);

        wait until falling_edge(clk);
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= x"0000";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        wait for 1 ns;
        assert fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               response_valid = '0' and
               sample_ready = '1' and
               system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000"
            report "all-different fault was not cleared before the next scenario"
            severity error;

        assert LANE_RESPONSE_TIMEOUT_CYCLES <= 255
            report "late-record test requires LANE_RESPONSE_TIMEOUT_CYCLES <= 255"
            severity failure;
        assert MISMATCH_PERSISTENCE >= 2
            report "Phase 3.4.3.6-A integration tests require MISMATCH_PERSISTENCE >= 2"
            severity failure;

        submit_initial_profile_and_wait(
            "initial triplex delayed A record",
            x"1100",
            x"4101",
            '0',
            "00",
            x"0000",
            x"0000",
            LANE_RESPONSE_TIMEOUT_CYCLES,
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
            "initial triplex delayed A record",
            x"4101",
            golden_result(x"1100", CAL_OFFSET),
            triplex_outlier_quality(0),
            '1',
            '1',
            REPLICA_A_ID,
            MODE_TRIPLEX_SUSPECT,
            "0111",
            "0001",
            "0000"
        );
        saved_sequence_id := response_sequence_id;
        saved_result_valid := result_valid;
        saved_result_data := result_data;
        saved_result_quality := result_quality;
        saved_diagnostic := diagnostic_event;
        saved_outlier_valid := outlier_id_valid_out;
        saved_outlier_id := outlier_id_out;
        for held_cycle in 1 to 2 loop
            wait until rising_edge(clk);
            wait for 1 ns;
            assert response_valid = '1' and response_ready = '0' and
                   response_sequence_id = saved_sequence_id and
                   result_valid = saved_result_valid and
                   result_data = saved_result_data and
                   result_quality = saved_result_quality and
                   diagnostic_event = saved_diagnostic and
                   outlier_id_valid_out = saved_outlier_valid and
                   outlier_id_out = saved_outlier_id
                report "late A record changed the registered response under backpressure"
                severity error;
            assert adapter_a_valid = '1'
                report "A did not remain valid after its late return"
                severity error;
        end loop;
        consume_response(response_ready);

        submit_initial_profile_and_wait(
            "clean triplex transaction after late A",
            x"1200",
            x"4102",
            '0',
            "00",
            x"0000",
            x"0000",
            0,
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
            "clean triplex transaction after late A",
            x"4102",
            golden_result(x"1200", CAL_OFFSET),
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

        submit_initial_profile_and_wait(
            "initial triplex stale A sequence",
            x"1300",
            x"4103",
            '1',
            "11",
            x"0000",
            x"0001",
            0,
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
            "initial triplex stale A sequence",
            x"4103",
            golden_result(x"1300", CAL_OFFSET),
            triplex_outlier_quality(0),
            '1',
            '1',
            REPLICA_A_ID,
            MODE_TRIPLEX_SUSPECT,
            "0111",
            "0001",
            "0000"
        );
        assert adapter_a_valid = '1' and adapter_a_sequence_id /= x"4103" and
               adapter_b_valid = '1' and adapter_c_valid = '1'
            report "stale A record was not excluded from the current-sequence pair"
            severity error;
        consume_response(response_ready);

        submit_initial_profile_and_wait(
            "clean triplex transaction after stale A",
            x"1400",
            x"4104",
            '0',
            "00",
            x"0000",
            x"0000",
            0,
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
            "clean triplex transaction after stale A",
            x"4104",
            golden_result(x"1400", CAL_OFFSET),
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

        submit_initial_profile_and_wait(
            "initial triplex missing A record",
            x"1500",
            x"4105",
            '1',
            "10",
            x"0000",
            x"0000",
            0,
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
            "initial triplex missing A record",
            x"4105",
            golden_result(x"1500", CAL_OFFSET),
            triplex_outlier_quality(0),
            '1',
            '1',
            REPLICA_A_ID,
            MODE_TRIPLEX_SUSPECT,
            "0111",
            "0001",
            "0000"
        );
        assert adapter_a_valid = '0' and
               adapter_b_valid = '1' and adapter_c_valid = '1'
            report "suppressed A did not leave the matching B/C pair"
            severity error;
        consume_response(response_ready);

        submit_initial_profile_and_wait(
            "clean triplex transaction after missing A",
            x"1600",
            x"4106",
            '0',
            "00",
            x"0000",
            x"0000",
            0,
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
            "clean triplex transaction after missing A",
            x"4106",
            golden_result(x"1600", CAL_OFFSET),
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

        wait until falling_edge(clk);
        fault_enable_b <= '1';
        fault_type_b <= "10";
        data_xor_mask_b <= (others => '0');
        sequence_xor_mask_b <= (others => '0');
        delay_cycles_b <= 0;
        fault_enable_c <= '1';
        fault_type_c <= "10";
        data_xor_mask_c <= (others => '0');
        sequence_xor_mask_c <= (others => '0');
        delay_cycles_c <= 0;
        submit_initial_profile_and_wait(
            "initial triplex only A eligible",
            x"1700",
            x"4107",
            '0',
            "00",
            x"0000",
            x"0000",
            0,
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
        check_invalid_response(
            "initial triplex only A eligible",
            x"4107",
            '1',
            MODE_TRIPLEX_NOMINAL,
            "0111",
            "0000",
            "0000"
        );
        assert adapter_a_valid = '1' and
               adapter_b_valid = '0' and adapter_c_valid = '0'
            report "only-one-eligible-record fault profile was not applied"
            severity error;
        consume_response(response_ready);

        wait until falling_edge(clk);
        fault_enable_b <= '0';
        fault_type_b <= "00";
        fault_enable_c <= '0';
        fault_type_c <= "00";
        submit_initial_profile_and_wait(
            "clean triplex transaction after insufficient records",
            x"1800",
            x"4108",
            '0',
            "00",
            x"0000",
            x"0000",
            0,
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
            "clean triplex transaction after insufficient records",
            x"4108",
            golden_result(x"1800", CAL_OFFSET),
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

        -- Phase 4.1 gap D: initial triplex ignores D's disagreement.
        persistent_sequence_id := to_unsigned(16#6D00#, 16);
        wait until falling_edge(clk);
        assert system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000" and
               response_valid = '0' and response_ready = '0' and
               sample_valid = '0' and sample_ready = '1' and
               standby_ready = '0'
            report "initial D-shadow test did not begin from clean nominal triplex"
            severity error;
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= x"0000";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '1';
        fault_type_d <= "01";
        data_xor_mask_d <= x"0001";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        sample_data <= x"D100";
        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        sample_sequence_id <= std_logic_vector(persistent_sequence_id);
        sample_valid <= '1';
        wait for 1 ns;
        assert sample_valid = '1' and sample_ready = '1' and
               request_accept = '1' and
               fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '1' and fault_type_d = "01" and
               data_xor_mask_d = x"0001" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0
            report "D-only data-corruption profile was not set before acceptance"
            severity error;

        wait until rising_edge(clk);
        wait for 1 ns;
        assert captured_sample_data = x"D100" and
               captured_sequence_id = std_logic_vector(persistent_sequence_id) and
               sample_ready = '0'
            report "initial D-shadow request was not accepted"
            severity error;
        sample_valid <= '0';
        expected_data := golden_result(x"D100", CAL_OFFSET);
        assert adapter_a_valid = '1' and
               adapter_b_valid = '1' and
               adapter_c_valid = '1' and
               adapter_d_valid = '1' and
               adapter_a_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_b_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_c_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_d_sequence_id = std_logic_vector(persistent_sequence_id)
            report "A/B/C/D records were not valid for the D-shadow request before close"
            severity error;
        assert adapter_a_data = expected_data and
               adapter_b_data = expected_data and
               adapter_c_data = expected_data and
               adapter_a_data = adapter_b_data and
               adapter_a_data = adapter_c_data and
               adapter_d_data = (expected_data xor x"0001") and
               adapter_d_data /= expected_data
            report "D disagreement did not leave the A/B/C golden triplex intact"
            severity error;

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
            report "timed out waiting for the initial D-shadow response"
            severity error;
        check_response(
            "initial triplex with disagreeing D",
            std_logic_vector(persistent_sequence_id),
            expected_data,
            RESULT_QUALITY_NOMINAL,
            '0',
            '0',
            "00",
            MODE_TRIPLEX_NOMINAL,
            "0111",
            "0000",
            "0000"
        );
        assert outlier_id_out = "00"
            report "inactive D was incorrectly reported as a unique active outlier"
            severity error;
        consume_response(response_ready);

        wait until falling_edge(clk);
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= x"0000";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '0';
        fault_type_d <= "00";
        data_xor_mask_d <= x"0000";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        wait for 1 ns;
        assert fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0 and
               response_valid = '0' and sample_valid = '0' and sample_ready = '1' and
               system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000"
            report "D corruption controls were not restored after shadow test"
            severity error;

        -- More than Q matching D observations must not qualify D before isolation.
        for shadow_sample_index in 1 to STANDBY_QUALIFY_SAMPLES + 1 loop
            persistent_sequence_id :=
                persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
            submit_initial_profile_and_wait(
                "pre-isolation matching D shadow sample",
                x"D200",
                std_logic_vector(persistent_sequence_id),
                '0',
                "00",
                x"0000",
                x"0000",
                0,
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
            expected_data := golden_result(x"D200", CAL_OFFSET);
            check_response(
                "pre-isolation matching D shadow sample",
                std_logic_vector(persistent_sequence_id),
                expected_data,
                RESULT_QUALITY_NOMINAL,
                '0',
                '0',
                "00",
                MODE_TRIPLEX_NOMINAL,
                "0111",
                "0000",
                "0000"
            );
            assert adapter_a_valid = '1' and
                   adapter_b_valid = '1' and
                   adapter_c_valid = '1' and
                   adapter_d_valid = '1' and
                   adapter_a_sequence_id = std_logic_vector(persistent_sequence_id) and
                   adapter_b_sequence_id = std_logic_vector(persistent_sequence_id) and
                   adapter_c_sequence_id = std_logic_vector(persistent_sequence_id) and
                   adapter_d_sequence_id = std_logic_vector(persistent_sequence_id) and
                   adapter_a_data = expected_data and
                   adapter_b_data = expected_data and
                   adapter_c_data = expected_data and
                   adapter_d_data = expected_data and
                   standby_ready = '0'
                report "pre-isolation matching D records or standby state were incorrect"
                severity error;
            consume_response(response_ready);
        end loop;
        assert system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000" and
               standby_ready = '0' and response_valid = '0' and
               sample_valid = '0' and sample_ready = '1'
            report "pre-isolation D observations changed the initial triplex state"
            severity error;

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

        -- Repeatedly keep D unavailable to prove it cannot qualify in duplex.
        for suppressed_d_count in 1 to STANDBY_QUALIFY_SAMPLES + 1 loop
            persistent_sequence_id :=
                persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
            submit_duplex_and_wait_for_response(
                "degraded B/C agreement with D suppressed",
                x"7100",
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
                "degraded B/C agreement with D suppressed",
                std_logic_vector(persistent_sequence_id),
                golden_result(x"7100", CAL_OFFSET),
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
        end loop;

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_b_profile_and_wait(
            "degraded missing active B",
            x"7200",
            std_logic_vector(persistent_sequence_id),
            '1',
            "10",
            x"0000",
            x"0000",
            0,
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
            "degraded missing active B",
            std_logic_vector(persistent_sequence_id),
            '1',
            MODE_SPARE_QUALIFYING,
            "0110",
            "0000",
            "0001"
        );
        assert adapter_b_valid = '0' and
               adapter_c_valid = '1' and
               adapter_c_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_d_valid = '1'
            report "degraded missing-B profile did not leave one active record"
            severity error;
        consume_response(response_ready);

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_b_profile_and_wait(
            "degraded stale active B sequence",
            x"7300",
            std_logic_vector(persistent_sequence_id),
            '1',
            "11",
            x"0000",
            x"0001",
            0,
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
            "degraded stale active B sequence",
            std_logic_vector(persistent_sequence_id),
            '1',
            MODE_SPARE_QUALIFYING,
            "0110",
            "0000",
            "0001"
        );
        assert adapter_b_valid = '1' and
               adapter_b_sequence_id /= std_logic_vector(persistent_sequence_id) and
               adapter_c_valid = '1' and
               adapter_c_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_d_valid = '1'
            report "degraded stale-B profile did not leave one eligible active record"
            severity error;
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

        -- Phase 4.1: C is the recovered-triplex outlier; B and D agree.
        wait until falling_edge(clk);
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= x"0000";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '0';
        fault_type_d <= "00";
        data_xor_mask_d <= x"0000";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        wait for 1 ns;
        assert system_mode = MODE_TRIPLEX_RECOVERED and
               active_replica_mask = "1110" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0001" and
               response_valid = '0' and
               response_ready = '0' and
               sample_ready = '1' and
               fault_enable_a = '0' and fault_type_a = "00" and
               fault_enable_b = '0' and fault_type_b = "00" and
               fault_enable_c = '0' and fault_type_c = "00" and
               fault_enable_d = '0' and fault_type_d = "00"
            report "recovered C-outlier test did not begin from an idle recovered state"
            severity error;
        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        wait until falling_edge(clk);
        assert system_mode = MODE_TRIPLEX_RECOVERED and
               active_replica_mask = "1110" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0001" and
               response_valid = '0' and response_ready = '0' and
               sample_ready = '1'
            report "recovered C-outlier request could not be submitted"
            severity error;
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '1';
        fault_type_c <= "01";
        data_xor_mask_c <= x"0001";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '0';
        fault_type_d <= "00";
        data_xor_mask_d <= x"0000";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        sample_data <= x"C100";
        sample_sequence_id <= std_logic_vector(persistent_sequence_id);
        sample_valid <= '1';
        wait for 1 ns;
        assert sample_valid = '1' and sample_ready = '1' and
               request_accept = '1' and response_ready = '0' and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '1' and fault_type_c = "01" and
               data_xor_mask_c = x"0001" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0
            report "recovered C-outlier profile was not configured before acceptance"
            severity error;

        wait until rising_edge(clk);
        wait for 1 ns;
        assert captured_sample_data = x"C100" and
               captured_sequence_id = std_logic_vector(persistent_sequence_id) and
               sample_ready = '0'
            report "recovered C-outlier request was not accepted"
            severity error;
        sample_valid <= '0';
        assert response_valid = '0' and
               adapter_b_valid = '1' and
               adapter_c_valid = '1' and
               adapter_d_valid = '1' and
               adapter_b_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_c_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_d_sequence_id = std_logic_vector(persistent_sequence_id)
            report "recovered C-outlier records were not valid for the current request before close"
            severity error;
        assert adapter_b_data = golden_result(x"C100", CAL_OFFSET) and
               adapter_d_data = golden_result(x"C100", CAL_OFFSET) and
               adapter_c_data = (golden_result(x"C100", CAL_OFFSET) xor x"0001") and
               adapter_b_data = adapter_d_data and
               adapter_c_data /= adapter_b_data
            report "recovered C-outlier case did not provide the matching B/D pair"
            severity error;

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
            report "timed out waiting for the recovered C-outlier response"
            severity error;
        check_response(
            "recovered-triplex C outlier",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"C100", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '1',
            '1',
            REPLICA_C_ID,
            MODE_TRIPLEX_RECOVERED,
            "1110",
            "0000",
            "0001"
        );
        consume_response(response_ready);

        wait until falling_edge(clk);
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= x"0000";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '0';
        fault_type_d <= "00";
        data_xor_mask_d <= x"0000";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        wait for 1 ns;
        assert fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0 and
               system_mode = MODE_TRIPLEX_RECOVERED and
               active_replica_mask = "1110" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0001" and
               response_valid = '0' and sample_ready = '1'
            report "C-outlier controls or recovered state were not restored"
            severity error;

        -- D is the recovered-triplex outlier; B and C agree.
        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        wait until falling_edge(clk);
        assert system_mode = MODE_TRIPLEX_RECOVERED and
               active_replica_mask = "1110" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0001" and
               response_valid = '0' and response_ready = '0' and
               sample_ready = '1'
            report "recovered D-outlier test did not begin from an idle recovered state"
            severity error;
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= x"0000";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '1';
        fault_type_d <= "01";
        data_xor_mask_d <= x"0001";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        sample_data <= x"C200";
        sample_sequence_id <= std_logic_vector(persistent_sequence_id);
        sample_valid <= '1';
        wait for 1 ns;
        assert sample_valid = '1' and sample_ready = '1' and
               request_accept = '1' and response_ready = '0' and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '1' and fault_type_d = "01" and
               data_xor_mask_d = x"0001" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0
            report "recovered D-outlier profile was not configured before acceptance"
            severity error;

        wait until rising_edge(clk);
        wait for 1 ns;
        assert captured_sample_data = x"C200" and
               captured_sequence_id = std_logic_vector(persistent_sequence_id) and
               sample_ready = '0'
            report "recovered D-outlier request was not accepted"
            severity error;
        sample_valid <= '0';
        assert response_valid = '0' and
               adapter_b_valid = '1' and
               adapter_c_valid = '1' and
               adapter_d_valid = '1' and
               adapter_b_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_c_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_d_sequence_id = std_logic_vector(persistent_sequence_id)
            report "recovered D-outlier records were not valid for the current request before close"
            severity error;
        assert adapter_b_data = golden_result(x"C200", CAL_OFFSET) and
               adapter_c_data = golden_result(x"C200", CAL_OFFSET) and
               adapter_d_data = (golden_result(x"C200", CAL_OFFSET) xor x"0001") and
               adapter_b_data = adapter_c_data and
               adapter_d_data /= adapter_b_data
            report "recovered D-outlier case did not provide the matching B/C pair"
            severity error;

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
            report "timed out waiting for the recovered D-outlier response"
            severity error;
        check_response(
            "recovered-triplex D outlier",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"C200", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '1',
            '1',
            REPLICA_D_ID,
            MODE_TRIPLEX_RECOVERED,
            "1110",
            "0000",
            "0001"
        );
        consume_response(response_ready);

        wait until falling_edge(clk);
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= x"0000";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '0';
        fault_type_d <= "00";
        data_xor_mask_d <= x"0000";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        wait for 1 ns;
        assert fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0 and
               system_mode = MODE_TRIPLEX_RECOVERED and
               active_replica_mask = "1110" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0001" and
               response_valid = '0' and sample_ready = '1'
            report "D-outlier controls or recovered state were not restored"
            severity error;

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

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_b_profile_and_wait(
            "recovered missing B with C/D agreement",
            x"F100",
            std_logic_vector(persistent_sequence_id),
            '1',
            "10",
            x"0000",
            x"0000",
            0,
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
            "recovered missing B with C/D agreement",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"F100", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '1',
            '1',
            REPLICA_B_ID,
            MODE_TRIPLEX_RECOVERED,
            "1110",
            "0000",
            "0001"
        );
        assert adapter_b_valid = '0' and
               adapter_c_valid = '1' and adapter_d_valid = '1' and
               adapter_c_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_d_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_c_data = golden_result(x"F100", CAL_OFFSET) and
               adapter_d_data = golden_result(x"F100", CAL_OFFSET)
            report "recovered missing-B case did not select the current C/D pair"
            severity error;
        consume_response(response_ready);

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_b_profile_and_wait(
            "recovered stale B sequence with C/D agreement",
            x"F200",
            std_logic_vector(persistent_sequence_id),
            '1',
            "11",
            x"0000",
            x"0001",
            0,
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
            "recovered stale B sequence with C/D agreement",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"F200", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '1',
            '1',
            REPLICA_B_ID,
            MODE_TRIPLEX_RECOVERED,
            "1110",
            "0000",
            "0001"
        );
        assert adapter_b_valid = '1' and
               adapter_b_sequence_id /= std_logic_vector(persistent_sequence_id) and
               adapter_c_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_d_sequence_id = std_logic_vector(persistent_sequence_id) and
               adapter_c_data = golden_result(x"F200", CAL_OFFSET) and
               adapter_d_data = golden_result(x"F200", CAL_OFFSET)
            report "recovered stale-B case did not select the current C/D pair"
            severity error;
        consume_response(response_ready);

        wait until falling_edge(clk);
        fault_enable_c <= '1';
        fault_type_c <= "10";
        data_xor_mask_c <= (others => '0');
        sequence_xor_mask_c <= (others => '0');
        delay_cycles_c <= 0;
        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_b_profile_and_wait(
            "recovered only D eligible",
            x"F300",
            std_logic_vector(persistent_sequence_id),
            '1',
            "10",
            x"0000",
            x"0000",
            0,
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
            "recovered only D eligible",
            std_logic_vector(persistent_sequence_id),
            '1',
            MODE_TRIPLEX_RECOVERED,
            "1110",
            "0000",
            "0001"
        );
        assert adapter_b_valid = '0' and adapter_c_valid = '0' and
               adapter_d_valid = '1' and
               adapter_d_sequence_id = std_logic_vector(persistent_sequence_id)
            report "recovered insufficient-record profiles were not applied"
            severity error;
        consume_response(response_ready);

        wait until falling_edge(clk);
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= (others => '0');
        sequence_xor_mask_c <= (others => '0');
        delay_cycles_c <= 0;
        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_b_profile_and_wait(
            "recovered unanimous agreement after missing records",
            x"F400",
            std_logic_vector(persistent_sequence_id),
            '0',
            "00",
            x"0000",
            x"0000",
            0,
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
            "recovered unanimous agreement after missing records",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"F400", CAL_OFFSET),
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

        -- Phase 3.4.3.6-B, Test 1: reset discards an incomplete collection.
        wait until falling_edge(clk);
        assert system_mode = MODE_TRIPLEX_RECOVERED and
               active_replica_mask = "1110" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0001" and
               response_valid = '0' and
               sample_ready = '1'
            report "collection-reset test did not begin from an idle recovered state"
            severity error;
        sample_valid <= '0';
        response_ready <= '0';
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
        wait for 1 ns;
        assert sample_valid = '0' and response_ready = '0' and
               fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0
            report "reset scenarios were not configured with normal adapter profiles"
            severity error;

        wait until falling_edge(clk);
        assert sample_ready = '1' and response_valid = '0' and sample_valid = '0'
            report "collection-reset request could not be submitted"
            severity error;
        sample_data <= x"2C00";
        sample_sequence_id <= x"6B01";
        sample_valid <= '1';
        wait until rising_edge(clk);
        wait for 1 ns;
        assert captured_sample_data = x"2C00" and
               captured_sequence_id = x"6B01" and
               sample_ready = '0'
            report "collection-reset request was not accepted"
            severity error;
        sample_valid <= '0';

        wait until falling_edge(clk);
        rst_n <= '0';
        wait until rising_edge(clk);
        wait for 1 ns;
        assert sample_valid = '0'
            report "sample_valid was not low during collection reset"
            severity error;
        check_reset_public_state("reset during transaction collection");

        wait until falling_edge(clk);
        rst_n <= '1';
        wait_for_nominal_after_reset("collection-reset recovery");
        assert sample_valid = '0' and response_valid = '0'
            report "discarded collection produced a response after reset release"
            severity error;

        submit_and_wait_for_response(
            "fresh nominal request after collection reset",
            x"2D00",
            x"6B02",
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
            "fresh nominal request after collection reset",
            x"6B02",
            golden_result(x"2D00", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '0',
            '0',
            "00",
            MODE_TRIPLEX_NOMINAL,
            "0111",
            "0000",
            "0000"
        );
        consume_response(response_ready);

        -- Phase 3.4.3.6-B, Test 2: reset clears a held response.
        wait until falling_edge(clk);
        assert system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000" and
               response_valid = '0' and
               sample_ready = '1'
            report "held-response reset test did not begin from clean nominal state"
            severity error;
        sample_valid <= '0';
        response_ready <= '0';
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
        wait for 1 ns;
        assert sample_valid = '0' and response_ready = '0' and
               fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0
            report "held-response reset adapters were not configured normally"
            severity error;

        submit_and_wait_for_response(
            "held response before synchronous reset",
            x"2E00",
            x"6B03",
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
            "held response before synchronous reset",
            x"6B03",
            golden_result(x"2E00", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '0',
            '0',
            "00",
            MODE_TRIPLEX_NOMINAL,
            "0111",
            "0000",
            "0000"
        );
        saved_sequence_id := response_sequence_id;
        saved_result_valid := result_valid;
        saved_result_data := result_data;
        saved_result_quality := result_quality;
        saved_diagnostic := diagnostic_event;
        saved_outlier_valid := outlier_id_valid_out;
        saved_outlier_id := outlier_id_out;
        wait until rising_edge(clk);
        wait for 1 ns;
        assert response_valid = '1' and response_ready = '0' and
               response_sequence_id = saved_sequence_id and
               result_valid = saved_result_valid and
               result_data = saved_result_data and
               result_quality = saved_result_quality and
               diagnostic_event = saved_diagnostic and
               outlier_id_valid_out = saved_outlier_valid and
               outlier_id_out = saved_outlier_id
            report "response changed while held before reset"
            severity error;

        wait until falling_edge(clk);
        rst_n <= '0';
        wait until rising_edge(clk);
        wait for 1 ns;
        check_reset_public_state("reset while response held under backpressure");

        wait until falling_edge(clk);
        rst_n <= '1';
        wait_for_nominal_after_reset("held-response reset recovery");
        for reset_idle_cycle in 1 to 3 loop
            wait until rising_edge(clk);
            wait for 1 ns;
            assert response_valid = '0' and
                   response_sequence_id = x"0000" and
                   result_valid = '0' and
                   result_data = x"0000" and
                   result_quality = RESULT_QUALITY_NOMINAL and
                   diagnostic_event = '0' and
                   outlier_id_valid_out = '0' and
                   outlier_id_out = "00" and
                   system_mode = MODE_TRIPLEX_NOMINAL and
                   active_replica_mask = "0111" and
                   suspect_replica_mask = "0000" and
                   isolated_replica_mask = "0000"
                report "held pre-reset response reappeared after reset release"
                severity error;
        end loop;

        wait until falling_edge(clk);
        response_ready <= '1';
        wait for 1 ns;
        assert response_ready = '1' and response_valid = '0'
            report "fresh post-reset request was not prepared with response_ready high"
            severity error;
        submit_and_wait_for_response(
            "fresh nominal request after held-response reset",
            x"2F00",
            x"6B04",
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
        response_ready <= '0';
        wait for 1 ns;
        check_response(
            "fresh nominal request after held-response reset",
            x"6B04",
            golden_result(x"2F00", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL,
            '0',
            '0',
            "00",
            MODE_TRIPLEX_NOMINAL,
            "0111",
            "0000",
            "0000"
        );
        consume_response(response_ready);
        assert response_valid = '0' and sample_ready = '1'
            report "fresh post-reset response was not consumed exactly once"
            severity error;

        -- Phase 4.1 gap A: isolate B, reset, then independently isolate C.
        persistent_sequence_id := to_unsigned(16#6C00#, 16);
        wait until falling_edge(clk);
        assert system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000" and
               response_valid = '0' and response_ready = '0' and
               sample_valid = '0' and sample_ready = '1'
            report "persistent B campaign did not begin from clean initial triplex"
            severity error;
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= x"0000";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '0';
        fault_type_d <= "00";
        data_xor_mask_d <= x"0000";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        wait for 1 ns;
        assert fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0
            report "persistent B adapters were not configured normally"
            severity error;

        for outlier_transaction_index in 1 to MISMATCH_PERSISTENCE loop
            persistent_sequence_id :=
                persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
            submit_initial_triplex_b_c_profile_and_wait(
                "persistent B outlier",
                x"B100",
                std_logic_vector(persistent_sequence_id),
                REPLICA_B_ID,
                sample_data,
                sample_sequence_id,
                sample_valid,
                fault_enable_b,
                fault_type_b,
                data_xor_mask_b,
                sequence_xor_mask_b,
                delay_cycles_b,
                fault_enable_c,
                fault_type_c,
                data_xor_mask_c,
                sequence_xor_mask_c,
                delay_cycles_c
            );
            if outlier_transaction_index < MISMATCH_PERSISTENCE then
                check_response(
                    "persistent B outlier before threshold",
                    std_logic_vector(persistent_sequence_id),
                    golden_result(x"B100", CAL_OFFSET),
                    RESULT_QUALITY_NOMINAL,
                    '1',
                    '1',
                    REPLICA_B_ID,
                    MODE_TRIPLEX_SUSPECT,
                    "0111",
                    "0010",
                    "0000"
                );
            else
                check_response(
                    "M-th persistent B outlier",
                    std_logic_vector(persistent_sequence_id),
                    golden_result(x"B100", CAL_OFFSET),
                    RESULT_QUALITY_DEGRADED,
                    '1',
                    '1',
                    REPLICA_B_ID,
                    MODE_DEGRADED_DUPLEX,
                    "0101",
                    "0000",
                    "0010"
                );
            end if;
            consume_response(response_ready);
        end loop;

        wait until falling_edge(clk);
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= x"0000";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '0';
        fault_type_d <= "00";
        data_xor_mask_d <= x"0000";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        wait for 1 ns;
        assert fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0 and
               system_mode = MODE_DEGRADED_DUPLEX and
               active_replica_mask = "0101" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0010" and
               response_valid = '0' and sample_ready = '1'
            report "B isolation or adapter controls were not restored"
            severity error;
        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_initial_triplex_b_c_profile_and_wait(
            "clean transaction after B isolation",
            x"B200",
            std_logic_vector(persistent_sequence_id),
            "00",
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_b,
            fault_type_b,
            data_xor_mask_b,
            sequence_xor_mask_b,
            delay_cycles_b,
            fault_enable_c,
            fault_type_c,
            data_xor_mask_c,
            sequence_xor_mask_c,
            delay_cycles_c
        );
        check_response(
            "clean transaction after B isolation",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"B200", CAL_OFFSET),
            RESULT_QUALITY_DEGRADED,
            '0',
            '0',
            "00",
            MODE_SPARE_QUALIFYING,
            "0101",
            "0000",
            "0010"
        );
        consume_response(response_ready);
        assert response_valid = '0' and sample_ready = '1' and
               system_mode = MODE_SPARE_QUALIFYING and
               active_replica_mask = "0101" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0010"
            report "B-isolated clean response was not consumed in degraded duplex"
            severity error;

        wait until falling_edge(clk);
        assert system_mode = MODE_SPARE_QUALIFYING and
               active_replica_mask = "0101" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0010" and
               response_valid = '0' and response_ready = '0' and
               sample_valid = '0' and sample_ready = '1'
            report "reset between B/C campaigns did not begin from an idle B-isolated state"
            severity error;
        rst_n <= '0';
        wait until rising_edge(clk);
        wait for 1 ns;
        check_reset_public_state("reset between B and C isolation campaigns");

        wait until falling_edge(clk);
        rst_n <= '1';
        wait_for_nominal_after_reset("recovery between B and C isolation campaigns");
        assert response_valid = '0' and
               system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000"
            report "B-isolation state or response remained after campaign reset"
            severity error;

        wait until falling_edge(clk);
        assert system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000" and
               response_valid = '0' and response_ready = '0' and
               sample_valid = '0' and sample_ready = '1'
            report "persistent C campaign did not begin from clean initial triplex"
            severity error;
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= x"0000";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '0';
        fault_type_d <= "00";
        data_xor_mask_d <= x"0000";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        wait for 1 ns;
        assert fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0
            report "persistent C adapters were not configured normally"
            severity error;

        for outlier_transaction_index in 1 to MISMATCH_PERSISTENCE loop
            persistent_sequence_id :=
                persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
            submit_initial_triplex_b_c_profile_and_wait(
                "persistent C outlier",
                x"C100",
                std_logic_vector(persistent_sequence_id),
                REPLICA_C_ID,
                sample_data,
                sample_sequence_id,
                sample_valid,
                fault_enable_b,
                fault_type_b,
                data_xor_mask_b,
                sequence_xor_mask_b,
                delay_cycles_b,
                fault_enable_c,
                fault_type_c,
                data_xor_mask_c,
                sequence_xor_mask_c,
                delay_cycles_c
            );
            if outlier_transaction_index < MISMATCH_PERSISTENCE then
                check_response(
                    "persistent C outlier before threshold",
                    std_logic_vector(persistent_sequence_id),
                    golden_result(x"C100", CAL_OFFSET),
                    RESULT_QUALITY_NOMINAL,
                    '1',
                    '1',
                    REPLICA_C_ID,
                    MODE_TRIPLEX_SUSPECT,
                    "0111",
                    "0100",
                    "0000"
                );
            else
                check_response(
                    "M-th persistent C outlier",
                    std_logic_vector(persistent_sequence_id),
                    golden_result(x"C100", CAL_OFFSET),
                    RESULT_QUALITY_DEGRADED,
                    '1',
                    '1',
                    REPLICA_C_ID,
                    MODE_DEGRADED_DUPLEX,
                    "0011",
                    "0000",
                    "0100"
                );
            end if;
            consume_response(response_ready);
        end loop;

        wait until falling_edge(clk);
        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '0';
        fault_type_b <= "00";
        data_xor_mask_b <= x"0000";
        sequence_xor_mask_b <= x"0000";
        delay_cycles_b <= 0;
        fault_enable_c <= '0';
        fault_type_c <= "00";
        data_xor_mask_c <= x"0000";
        sequence_xor_mask_c <= x"0000";
        delay_cycles_c <= 0;
        fault_enable_d <= '0';
        fault_type_d <= "00";
        data_xor_mask_d <= x"0000";
        sequence_xor_mask_d <= x"0000";
        delay_cycles_d <= 0;
        wait for 1 ns;
        assert fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and sequence_xor_mask_a = x"0000" and
               delay_cycles_a = 0 and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and sequence_xor_mask_b = x"0000" and
               delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and sequence_xor_mask_c = x"0000" and
               delay_cycles_c = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and sequence_xor_mask_d = x"0000" and
               delay_cycles_d = 0 and
               system_mode = MODE_DEGRADED_DUPLEX and
               active_replica_mask = "0011" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0100" and
               response_valid = '0' and sample_ready = '1'
            report "C isolation or adapter controls were not restored"
            severity error;
        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_initial_triplex_b_c_profile_and_wait(
            "clean transaction after C isolation",
            x"C200",
            std_logic_vector(persistent_sequence_id),
            "00",
            sample_data,
            sample_sequence_id,
            sample_valid,
            fault_enable_b,
            fault_type_b,
            data_xor_mask_b,
            sequence_xor_mask_b,
            delay_cycles_b,
            fault_enable_c,
            fault_type_c,
            data_xor_mask_c,
            sequence_xor_mask_c,
            delay_cycles_c
        );
        check_response(
            "clean transaction after C isolation",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"C200", CAL_OFFSET),
            RESULT_QUALITY_DEGRADED,
            '0',
            '0',
            "00",
            MODE_SPARE_QUALIFYING,
            "0011",
            "0000",
            "0100"
        );
        consume_response(response_ready);
        assert response_valid = '0' and sample_ready = '1' and
               system_mode = MODE_SPARE_QUALIFYING and
               active_replica_mask = "0011" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0100"
            report "C-isolated clean response was not consumed in degraded duplex"
            severity error;

        report "AVFT CORE PHASE 1 AND 3.4.3.2-3.4.3.6-B AND PHASE 4.1 ALL-DIFFERENT, RECOVERED C/D, INITIAL B/C ISOLATION, AND INITIAL D SHADOW MONITORING TESTS PASSED"
            severity note;
        simulation_done <= '1';
        wait;
    end process stimulus;
end architecture test;
