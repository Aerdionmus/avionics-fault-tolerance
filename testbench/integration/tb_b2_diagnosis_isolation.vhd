library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.avft_types_pkg.all;

entity tb_b2_diagnosis_isolation is
    generic (
        W                : positive range 1 to 255 := 2;
        M                : positive range 1 to 255 := 2;
        CAL_OFFSET       : natural range 0 to 65535 := 16;
        OUTPUT_DIRECTORY : string := "";
        RUN_ID           : string := "";
        SCENARIO_ID      : string := "B2_DIRECTED_DIAGNOSIS_ISOLATION";
        SENSITIVITY_ONLY : boolean := false
    );
end entity tb_b2_diagnosis_isolation;

architecture test of tb_b2_diagnosis_isolation is
    constant PROFILE_ID          : string := "B2";
    constant LANE_COUNT          : positive := 3;
    constant MAX_TRANSACTIONS    : positive := 791;
    constant MAX_REPLICA_RECORDS : positive := MAX_TRANSACTIONS * LANE_COUNT;
    constant MAX_EVENTS          : positive := 65536;
    constant DATA_FAULT_TYPE     : std_logic_vector(1 downto 0) := "01";
    constant SUPPRESS_FAULT_TYPE : std_logic_vector(1 downto 0) := "10";
    constant STALE_FAULT_TYPE    : std_logic_vector(1 downto 0) := "11";

    subtype lane_index_t is natural range 0 to 2;
    subtype optional_lane_index_t is integer range -1 to 2;

    type fault_profile_t is record
        enabled            : std_logic;
        fault_type         : std_logic_vector(1 downto 0);
        data_xor_mask      : std_logic_vector(15 downto 0);
        sequence_xor_mask  : std_logic_vector(15 downto 0);
        delay_cycles       : natural range 0 to 255;
    end record fault_profile_t;

    constant NORMAL_PROFILE : fault_profile_t := (
        enabled           => '0',
        fault_type        => "00",
        data_xor_mask     => (others => '0'),
        sequence_xor_mask => (others => '0'),
        delay_cycles      => 0
    );

    type fault_profile_array_t is array (lane_index_t) of fault_profile_t;
    type fault_id_array_t is array (lane_index_t) of natural;
    type boolean_array_t is array (lane_index_t) of boolean;
    type std_logic_array_t is array (lane_index_t) of std_logic;
    type slv2_array_t is array (lane_index_t) of std_logic_vector(1 downto 0);
    type slv16_array_t is array (lane_index_t) of std_logic_vector(15 downto 0);
    type delay_array_t is array (lane_index_t) of natural range 0 to 255;

    constant NORMAL_PROFILES : fault_profile_array_t := (
        others => NORMAL_PROFILE
    );

    type transaction_terminal_t is (
        TX_OPEN,
        TX_RESPONSE_HANDSHAKEN,
        TX_RESET_ABORTED_BEFORE_PRODUCTION,
        TX_RESET_ABORTED_AFTER_PRODUCTION,
        TX_PRODUCED_UNCONSUMED_AT_RUN_END,
        TX_NO_RESPONSE_AT_RUN_END
    );

    type transaction_record_t is record
        transaction_index          : natural;
        accepted_cycle             : natural;
        request_sequence_id        : std_logic_vector(15 downto 0);
        accepted_sample            : std_logic_vector(15 downto 0);
        golden_result_value        : std_logic_vector(15 downto 0);
        close_observed             : boolean;
        close_cycle                : natural;
        pre_close_mode             : system_mode_t;
        post_close_mode            : system_mode_t;
        pre_close_active_mask      : std_logic_vector(3 downto 0);
        post_close_active_mask     : std_logic_vector(3 downto 0);
        pre_close_suspect_mask     : std_logic_vector(3 downto 0);
        post_close_suspect_mask    : std_logic_vector(3 downto 0);
        pre_close_isolated_mask    : std_logic_vector(3 downto 0);
        post_close_isolated_mask   : std_logic_vector(3 downto 0);
        response_produced          : boolean;
        response_production_cycle  : natural;
        response_handshake         : boolean;
        response_handshake_cycle   : natural;
        response_sequence_id       : std_logic_vector(15 downto 0);
        result_valid_value         : std_logic;
        result_data_value          : std_logic_vector(15 downto 0);
        result_quality_value       : result_quality_t;
        diagnostic_event_value     : std_logic;
        outlier_id_valid_value     : std_logic;
        outlier_id_value           : std_logic_vector(1 downto 0);
        reset_aborted              : boolean;
        reset_abort_cycle          : natural;
        terminal_status            : transaction_terminal_t;
    end record transaction_record_t;

    constant EMPTY_TRANSACTION : transaction_record_t := (
        transaction_index         => 0,
        accepted_cycle            => 0,
        request_sequence_id       => (others => '0'),
        accepted_sample           => (others => '0'),
        golden_result_value       => (others => '0'),
        close_observed            => false,
        close_cycle               => 0,
        pre_close_mode            => MODE_INITIALISING,
        post_close_mode           => MODE_INITIALISING,
        pre_close_active_mask     => (others => '0'),
        post_close_active_mask    => (others => '0'),
        pre_close_suspect_mask    => (others => '0'),
        post_close_suspect_mask   => (others => '0'),
        pre_close_isolated_mask   => (others => '0'),
        post_close_isolated_mask  => (others => '0'),
        response_produced         => false,
        response_production_cycle => 0,
        response_handshake        => false,
        response_handshake_cycle  => 0,
        response_sequence_id      => (others => '0'),
        result_valid_value        => '0',
        result_data_value         => (others => '0'),
        result_quality_value      => RESULT_QUALITY_NOMINAL,
        diagnostic_event_value    => '0',
        outlier_id_valid_value    => '0',
        outlier_id_value          => "00",
        reset_aborted             => false,
        reset_abort_cycle         => 0,
        terminal_status           => TX_OPEN
    );

    type transaction_buffer_t is array (1 to MAX_TRANSACTIONS) of
        transaction_record_t;

    type replica_record_t is record
        transaction_index          : natural;
        request_sequence_id        : std_logic_vector(15 downto 0);
        replica_index              : lane_index_t;
        fault_event_id             : natural;
        commanded_profile          : fault_profile_t;
        raw_valid                  : std_logic;
        raw_sequence_id            : std_logic_vector(15 downto 0);
        raw_data                   : std_logic_vector(15 downto 0);
        adapted_valid              : std_logic;
        adapted_sequence_id        : std_logic_vector(15 downto 0);
        adapted_data               : std_logic_vector(15 downto 0);
        record_sample_cycle        : natural;
        adapted_valid_asserted     : boolean;
        adapted_valid_assert_cycle : natural;
    end record replica_record_t;

    constant EMPTY_REPLICA_RECORD : replica_record_t := (
        transaction_index          => 0,
        request_sequence_id        => (others => '0'),
        replica_index              => 0,
        fault_event_id             => 0,
        commanded_profile          => NORMAL_PROFILE,
        raw_valid                  => '0',
        raw_sequence_id            => (others => '0'),
        raw_data                   => (others => '0'),
        adapted_valid              => '0',
        adapted_sequence_id        => (others => '0'),
        adapted_data               => (others => '0'),
        record_sample_cycle        => 0,
        adapted_valid_asserted     => false,
        adapted_valid_assert_cycle => 0
    );

    type replica_record_buffer_t is array (1 to MAX_REPLICA_RECORDS) of
        replica_record_t;

    type event_kind_t is (
        EVENT_RUN_START,
        EVENT_REQUEST_ACCEPT,
        EVENT_FAULT_ACTIVATION,
        EVENT_FAULT_RESTORATION,
        EVENT_FAULT_RESET_TERMINATION,
        EVENT_RESPONSE_PRODUCTION,
        EVENT_RESPONSE_HANDSHAKE,
        EVENT_DIAGNOSTIC_EVENT,
        EVENT_OUTLIER_REPORTED,
        EVENT_ADAPTED_VALID_ASSERT,
        EVENT_ISOLATION_TRANSITION,
        EVENT_MODE_TRANSITION,
        EVENT_RESET_ASSERTED,
        EVENT_RESET_DEASSERTED,
        EVENT_RESET_ABORT,
        EVENT_RUN_END
    );

    type edge_phase_t is (
        EDGE_PRE_FIRST_RISING,
        EDGE_PRE_RISING,
        EDGE_POST_RISING_SETTLED,
        EDGE_FALLING,
        EDGE_BETWEEN_EDGES
    );

    type detail_code_t is (
        DETAIL_NA,
        DETAIL_MODE_AND_MASK_CHANGED,
        DETAIL_RESET_BEFORE_PRODUCTION,
        DETAIL_RESET_AFTER_PRODUCTION
    );

    type event_record_t is record
        event_index               : natural;
        observation_id            : natural;
        fault_event_id            : natural;
        cycle_index               : natural;
        transaction_index         : natural;
        simulation_time           : time;
        edge_phase                : edge_phase_t;
        event_kind                : event_kind_t;
        replica_index             : optional_lane_index_t;
        fault_profile             : fault_profile_t;
        has_response_sequence     : boolean;
        response_sequence_id      : std_logic_vector(15 downto 0);
        has_reported_outlier      : boolean;
        reported_outlier_id       : std_logic_vector(1 downto 0);
        has_state_snapshot        : boolean;
        mode_before               : system_mode_t;
        mode_after                : system_mode_t;
        active_mask_before        : std_logic_vector(3 downto 0);
        active_mask_after         : std_logic_vector(3 downto 0);
        suspect_mask_before       : std_logic_vector(3 downto 0);
        suspect_mask_after        : std_logic_vector(3 downto 0);
        isolated_mask_before      : std_logic_vector(3 downto 0);
        isolated_mask_after       : std_logic_vector(3 downto 0);
        detail_code               : detail_code_t;
    end record event_record_t;

    constant EMPTY_EVENT : event_record_t := (
        event_index           => 0,
        observation_id        => 0,
        fault_event_id        => 0,
        cycle_index           => 0,
        transaction_index    => 0,
        simulation_time       => 0 ns,
        edge_phase            => EDGE_BETWEEN_EDGES,
        event_kind            => EVENT_RUN_START,
        replica_index         => -1,
        fault_profile         => NORMAL_PROFILE,
        has_response_sequence => false,
        response_sequence_id  => (others => '0'),
        has_reported_outlier  => false,
        reported_outlier_id   => "00",
        has_state_snapshot    => false,
        mode_before           => MODE_INITIALISING,
        mode_after            => MODE_INITIALISING,
        active_mask_before    => (others => '0'),
        active_mask_after     => (others => '0'),
        suspect_mask_before   => (others => '0'),
        suspect_mask_after    => (others => '0'),
        isolated_mask_before  => (others => '0'),
        isolated_mask_after   => (others => '0'),
        detail_code           => DETAIL_NA
    );

    type event_buffer_t is array (1 to MAX_EVENTS) of event_record_t;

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

    function replica_slot(
        transaction_index : natural;
        replica_index : lane_index_t
    ) return positive is
    begin
        return ((transaction_index - 1) * LANE_COUNT) +
               replica_index + 1;
    end function replica_slot;

    function is_normal_profile(value : fault_profile_t) return boolean is
    begin
        return value.enabled = NORMAL_PROFILE.enabled and
               value.fault_type = NORMAL_PROFILE.fault_type and
               value.data_xor_mask = NORMAL_PROFILE.data_xor_mask and
               value.sequence_xor_mask = NORMAL_PROFILE.sequence_xor_mask and
               value.delay_cycles = NORMAL_PROFILE.delay_cycles;
    end function is_normal_profile;

    function same_profile(
        left_value  : fault_profile_t;
        right_value : fault_profile_t
    ) return boolean is
    begin
        return left_value.enabled = right_value.enabled and
               left_value.fault_type = right_value.fault_type and
               left_value.data_xor_mask = right_value.data_xor_mask and
               left_value.sequence_xor_mask = right_value.sequence_xor_mask and
               left_value.delay_cycles = right_value.delay_cycles;
    end function same_profile;

    function data_profile(mask_value : std_logic_vector(15 downto 0))
        return fault_profile_t is
    begin
        return (
            enabled           => '1',
            fault_type        => DATA_FAULT_TYPE,
            data_xor_mask     => mask_value,
            sequence_xor_mask => (others => '0'),
            delay_cycles      => 0
        );
    end function data_profile;

    function suppression_profile return fault_profile_t is
    begin
        return (
            enabled           => '1',
            fault_type        => SUPPRESS_FAULT_TYPE,
            data_xor_mask     => (others => '0'),
            sequence_xor_mask => (others => '0'),
            delay_cycles      => 0
        );
    end function suppression_profile;

    function stale_profile(mask_value : std_logic_vector(15 downto 0))
        return fault_profile_t is
    begin
        return (
            enabled           => '1',
            fault_type        => STALE_FAULT_TYPE,
            data_xor_mask     => (others => '0'),
            sequence_xor_mask => mask_value,
            delay_cycles      => 0
        );
    end function stale_profile;

    function delayed_profile(cycles_value : natural) return fault_profile_t is
    begin
        return (
            enabled           => '0',
            fault_type        => "00",
            data_xor_mask     => (others => '0'),
            sequence_xor_mask => (others => '0'),
            delay_cycles      => cycles_value
        );
    end function delayed_profile;

    function decimal_text(value : natural) return string is
        variable reversed_digits : string(1 to 32);
        variable result_digits   : string(1 to 32);
        variable digit_count     : natural := 0;
        variable remaining_value : natural := value;
    begin
        if remaining_value = 0 then
            return "0";
        end if;
        while remaining_value > 0 loop
            digit_count := digit_count + 1;
            reversed_digits(digit_count) :=
                character'val(character'pos('0') + (remaining_value mod 10));
            remaining_value := remaining_value / 10;
        end loop;
        for digit_index in 1 to digit_count loop
            result_digits(digit_index) :=
                reversed_digits(digit_count - digit_index + 1);
        end loop;
        return result_digits(1 to digit_count);
    end function decimal_text;

    function identifier_text(prefix_value : string; value : natural)
        return string is
        variable digits          : string(1 to 32);
        variable result_value    : string(1 to 40);
        variable digit_count     : natural := 0;
        variable output_position : natural := 1;
        variable remaining_value : natural := value;
        variable swap_character  : character;
    begin
        if remaining_value = 0 then
            digits(1) := '0';
            digit_count := 1;
        else
            while remaining_value > 0 loop
                digit_count := digit_count + 1;
                digits(digit_count) :=
                    character'val(character'pos('0') + (remaining_value mod 10));
                remaining_value := remaining_value / 10;
            end loop;
            for digit_index in 1 to digit_count / 2 loop
                swap_character := digits(digit_index);
                digits(digit_index) :=
                    digits(digit_count - digit_index + 1);
                digits(digit_count - digit_index + 1) := swap_character;
            end loop;
        end if;
        for prefix_index in prefix_value'range loop
            result_value(output_position) := prefix_value(prefix_index);
            output_position := output_position + 1;
        end loop;
        if digit_count < 6 then
            for padding_index in 1 to 6 - digit_count loop
                result_value(output_position) := '0';
                output_position := output_position + 1;
            end loop;
        end if;
        for digit_index in 1 to digit_count loop
            result_value(output_position) := digits(digit_index);
            output_position := output_position + 1;
        end loop;
        return result_value(1 to output_position - 1);
    end function identifier_text;

    function csv_quoted(value : string) return string is
        variable result_value : string(1 to (2 * value'length) + 2);
        variable output_index : natural := 1;
    begin
        result_value(output_index) := '"';
        output_index := output_index + 1;
        for character_index in value'range loop
            if value(character_index) = '"' then
                result_value(output_index) := '"';
                output_index := output_index + 1;
            end if;
            result_value(output_index) := value(character_index);
            output_index := output_index + 1;
        end loop;
        result_value(output_index) := '"';
        return result_value(1 to output_index);
    end function csv_quoted;

    procedure append_field(
        variable output_line : inout line;
        variable first_field : inout boolean;
        constant value : in string
    ) is
    begin
        if not first_field then
            write(output_line, string'(","));
        end if;
        write(output_line, csv_quoted(value));
        first_field := false;
    end procedure append_field;

    function bit_text(value : std_logic) return string is
    begin
        case value is
            when '0' => return "0";
            when '1' => return "1";
            when others =>
                assert false report "Non-binary value in B2 CSV record"
                    severity failure;
                return "NA";
        end case;
    end function bit_text;

    function boolean_text(value : boolean) return string is
    begin
        if value then
            return "1";
        end if;
        return "0";
    end function boolean_text;

    function binary_text(value : std_logic_vector) return string is
        variable result_value : string(1 to value'length);
        variable output_index : natural := 1;
    begin
        for bit_index in value'range loop
            case value(bit_index) is
                when '0' => result_value(output_index) := '0';
                when '1' => result_value(output_index) := '1';
                when others =>
                    assert false report "Non-binary vector in B2 CSV record"
                        severity failure;
                    result_value(output_index) := '0';
            end case;
            output_index := output_index + 1;
        end loop;
        return result_value;
    end function binary_text;

    function hex_digit(value : std_logic_vector(3 downto 0)) return character is
    begin
        case value is
            when "0000" => return '0';
            when "0001" => return '1';
            when "0010" => return '2';
            when "0011" => return '3';
            when "0100" => return '4';
            when "0101" => return '5';
            when "0110" => return '6';
            when "0111" => return '7';
            when "1000" => return '8';
            when "1001" => return '9';
            when "1010" => return 'A';
            when "1011" => return 'B';
            when "1100" => return 'C';
            when "1101" => return 'D';
            when "1110" => return 'E';
            when "1111" => return 'F';
            when others =>
                assert false report "Non-binary hex value in B2 CSV record"
                    severity failure;
                return '0';
        end case;
    end function hex_digit;

    function hex16_text(value : std_logic_vector(15 downto 0)) return string is
        variable result_value : string(1 to 4);
    begin
        for nibble_index in 0 to 3 loop
            result_value(nibble_index + 1) :=
                hex_digit(value(15 - 4 * nibble_index downto
                                12 - 4 * nibble_index));
        end loop;
        return result_value;
    end function hex16_text;

    function lane_name(index_value : optional_lane_index_t) return string is
    begin
        case index_value is
            when 0 => return "A";
            when 1 => return "B";
            when 2 => return "C";
            when others => return "NA";
        end case;
    end function lane_name;

    function fault_command_text(value : std_logic_vector(1 downto 0))
        return string is
    begin
        case value is
            when "00" => return "NONE";
            when "01" => return "DATA_CORRUPTION";
            when "10" => return "VALID_SUPPRESSION";
            when "11" => return "STALE_SEQUENCE";
            when others =>
                assert false report "Unknown B2 adapter fault command"
                    severity failure;
                return "NA";
        end case;
    end function fault_command_text;

    function logical_fault_text(value : fault_profile_t) return string is
    begin
        if value.delay_cycles > 0 then
            if value.enabled = '1' and value.fault_type /= "00" then
                return "COMBINED";
            end if;
            return "DELAYED_VALIDITY";
        end if;
        if value.enabled = '0' or value.fault_type = "00" then
            return "NONE";
        end if;
        case value.fault_type is
            when "01" => return "DATA_CORRUPTION";
            when "10" => return "VALID_SUPPRESSION";
            when "11" => return "STALE_SEQUENCE";
            when others =>
                assert false report "Unknown B2 logical fault class"
                    severity failure;
                return "NA";
        end case;
    end function logical_fault_text;

    function quality_text(value : result_quality_t) return string is
    begin
        case value is
            when RESULT_QUALITY_NOMINAL => return "NOMINAL";
            when RESULT_QUALITY_DEGRADED => return "DEGRADED";
            when RESULT_QUALITY_INVALID => return "INVALID";
            when RESULT_QUALITY_RESERVED => return "RESERVED";
            when others =>
                assert false report "Unknown B2 response quality"
                    severity failure;
                return "NA";
        end case;
    end function quality_text;

    function mode_text(value : system_mode_t) return string is
    begin
        case value is
            when MODE_INITIALISING => return "INITIALISING";
            when MODE_TRIPLEX_NOMINAL => return "TRIPLEX_NOMINAL";
            when MODE_TRIPLEX_SUSPECT => return "TRIPLEX_SUSPECT";
            when MODE_DEGRADED_DUPLEX => return "DEGRADED_DUPLEX";
            when MODE_SPARE_QUALIFYING => return "SPARE_QUALIFYING";
            when MODE_TRIPLEX_RECOVERED => return "TRIPLEX_RECOVERED";
            when others =>
                assert false report "Unknown B2 system mode"
                    severity failure;
                return "NA";
        end case;
    end function mode_text;

    function event_type_text(value : event_kind_t) return string is
    begin
        case value is
            when EVENT_RUN_START => return "RUN_START";
            when EVENT_REQUEST_ACCEPT => return "REQUEST_ACCEPT";
            when EVENT_FAULT_ACTIVATION => return "FAULT_ACTIVATION";
            when EVENT_FAULT_RESTORATION => return "FAULT_RESTORATION";
            when EVENT_FAULT_RESET_TERMINATION =>
                return "FAULT_RESET_TERMINATION";
            when EVENT_RESPONSE_PRODUCTION => return "RESPONSE_PRODUCTION";
            when EVENT_RESPONSE_HANDSHAKE => return "RESPONSE_HANDSHAKE";
            when EVENT_DIAGNOSTIC_EVENT => return "DIAGNOSTIC_EVENT";
            when EVENT_OUTLIER_REPORTED => return "OUTLIER_REPORTED";
            when EVENT_ADAPTED_VALID_ASSERT => return "ADAPTED_VALID_ASSERT";
            when EVENT_ISOLATION_TRANSITION => return "ISOLATION_TRANSITION";
            when EVENT_MODE_TRANSITION => return "MODE_TRANSITION";
            when EVENT_RESET_ASSERTED => return "RESET_ASSERTED";
            when EVENT_RESET_DEASSERTED => return "RESET_DEASSERTED";
            when EVENT_RESET_ABORT => return "RESET_ABORT";
            when EVENT_RUN_END => return "RUN_END";
        end case;
    end function event_type_text;

    function edge_phase_text(value : edge_phase_t) return string is
    begin
        case value is
            when EDGE_PRE_FIRST_RISING => return "PRE_FIRST_RISING";
            when EDGE_PRE_RISING => return "PRE_RISING";
            when EDGE_POST_RISING_SETTLED => return "POST_RISING_SETTLED";
            when EDGE_FALLING => return "FALLING";
            when EDGE_BETWEEN_EDGES => return "BETWEEN_EDGES";
        end case;
    end function edge_phase_text;

    function detail_text(value : detail_code_t) return string is
    begin
        case value is
            when DETAIL_NA => return "NA";
            when DETAIL_MODE_AND_MASK_CHANGED =>
                return "MODE_AND_MASK_CHANGED";
            when DETAIL_RESET_BEFORE_PRODUCTION =>
                return "RESET_BEFORE_PRODUCTION";
            when DETAIL_RESET_AFTER_PRODUCTION =>
                return "RESET_AFTER_PRODUCTION";
        end case;
    end function detail_text;

    function terminal_status_text(value : transaction_terminal_t) return string is
    begin
        case value is
            when TX_RESPONSE_HANDSHAKEN => return "RESPONSE_HANDSHAKEN";
            when TX_RESET_ABORTED_BEFORE_PRODUCTION =>
                return "RESET_ABORTED_BEFORE_PRODUCTION";
            when TX_RESET_ABORTED_AFTER_PRODUCTION =>
                return "RESET_ABORTED_AFTER_PRODUCTION_BEFORE_HANDSHAKE";
            when TX_PRODUCED_UNCONSUMED_AT_RUN_END =>
                return "PRODUCED_UNCONSUMED_AT_RUN_END";
            when TX_NO_RESPONSE_AT_RUN_END => return "NO_RESPONSE_AT_RUN_END";
            when TX_OPEN =>
                assert false report "Open B2 transaction cannot be written"
                    severity failure;
                return "NA";
        end case;
    end function terminal_status_text;

    signal clk                   : std_logic := '0';
    signal rst_n                 : std_logic := '1';
    signal sample_valid          : std_logic := '0';
    signal sample_ready          : std_logic;
    signal sample_data           : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal sample_sequence_id    : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal request_accept        : std_logic;
    signal captured_sample_data  : std_logic_vector(15 downto 0);
    signal captured_sequence_id  : std_logic_vector(15 downto 0);
    signal transaction_pending   : std_logic;
    signal collection_active     : std_logic;
    signal transaction_close    : std_logic;
    signal triplex_close         : std_logic;

    signal raw_valid             : std_logic_array_t := (others => '0');
    signal raw_sequence_id       : slv16_array_t := (others => (others => '0'));
    signal raw_data              : slv16_array_t := (others => (others => '0'));
    signal fault_enable          : std_logic_array_t := (others => '0');
    signal fault_type            : slv2_array_t := (others => (others => '0'));
    signal data_xor_mask         : slv16_array_t := (others => (others => '0'));
    signal sequence_xor_mask     : slv16_array_t := (others => (others => '0'));
    signal delay_cycles          : delay_array_t := (others => 0);
    signal adapted_valid         : std_logic_array_t := (others => '0');
    signal adapted_sequence_id   : slv16_array_t := (others => (others => '0'));
    signal adapted_data          : slv16_array_t := (others => (others => '0'));
    signal voter_valid           : std_logic_array_t := (others => '0');

    signal selected_result_valid : std_logic;
    signal selected_result_sequence_id : std_logic_vector(15 downto 0);
    signal selected_result_data  : std_logic_vector(15 downto 0);
    signal agreement_mask        : std_logic_vector(3 downto 0);
    signal voter_outlier_valid   : std_logic;
    signal voter_outlier_id      : std_logic_vector(1 downto 0);
    signal mismatch_a_count      : natural range 0 to M;
    signal mismatch_b_count      : natural range 0 to M;
    signal mismatch_c_count      : natural range 0 to M;
    signal isolation_request     : std_logic;
    signal isolation_replica_id  : std_logic_vector(1 downto 0);
    signal system_mode           : system_mode_t;
    signal active_mask           : std_logic_vector(3 downto 0);
    signal suspect_mask          : std_logic_vector(3 downto 0);
    signal isolated_mask         : std_logic_vector(3 downto 0);

    signal response_ready        : std_logic := '0';
    signal response_valid        : std_logic;
    signal response_sequence_id  : std_logic_vector(15 downto 0);
    signal result_valid          : std_logic;
    signal result_data           : std_logic_vector(15 downto 0);
    signal result_quality        : result_quality_t;
    signal diagnostic_event      : std_logic;
    signal outlier_id_valid_out  : std_logic;
    signal outlier_id_out        : std_logic_vector(1 downto 0);
    signal simulation_done       : std_logic := '0';

begin
    request_accept <= sample_valid and sample_ready and rst_n;
    triplex_close <= '1' when transaction_close = '1' and
                      (system_mode = MODE_TRIPLEX_NOMINAL or
                       system_mode = MODE_TRIPLEX_SUSPECT)
                     else '0';
    voter_valid(0) <= transaction_pending and adapted_valid(0);
    voter_valid(1) <= transaction_pending and adapted_valid(1);
    voter_valid(2) <= transaction_pending and adapted_valid(2);

    u_transaction_controller : entity work.transaction_controller
        generic map (
            LANE_RESPONSE_TIMEOUT_CYCLES => W
        )
        port map (
            clk                  => clk,
            rst_n                => rst_n,
            sample_valid         => sample_valid,
            sample_data          => sample_data,
            sample_sequence_id   => sample_sequence_id,
            response_valid       => response_valid,
            response_ready       => response_ready,
            sample_ready         => sample_ready,
            captured_sample_data => captured_sample_data,
            captured_sequence_id => captured_sequence_id,
            transaction_pending  => transaction_pending,
            collection_active    => collection_active,
            transaction_close    => transaction_close
        );

    replica_lanes : for lane in lane_index_t generate
        u_processing_replica : entity work.processing_replica
            generic map (
                CAL_OFFSET => CAL_OFFSET
            )
            port map (
                sample_data         => captured_sample_data,
                sample_sequence_id  => captured_sequence_id,
                replica_valid       => raw_valid(lane),
                replica_sequence_id => raw_sequence_id(lane),
                replica_data        => raw_data(lane)
            );

        u_fault_adapter : entity work.tb_record_fault_adapter
            port map (
                clk                 => clk,
                rst_n               => rst_n,
                request_accept      => request_accept,
                raw_valid           => raw_valid(lane),
                raw_sequence_id     => raw_sequence_id(lane),
                raw_data            => raw_data(lane),
                fault_enable        => fault_enable(lane),
                fault_type          => fault_type(lane),
                data_xor_mask       => data_xor_mask(lane),
                sequence_xor_mask   => sequence_xor_mask(lane),
                delay_cycles        => delay_cycles(lane),
                adapted_valid       => adapted_valid(lane),
                adapted_sequence_id => adapted_sequence_id(lane),
                adapted_data        => adapted_data(lane)
            );
    end generate replica_lanes;

    u_active_set_voter : entity work.active_set_voter
        port map (
            expected_sequence_id        => captured_sequence_id,
            active_replica_mask         => active_mask,
            replica_a_valid             => voter_valid(0),
            replica_a_sequence_id       => adapted_sequence_id(0),
            replica_a_data              => adapted_data(0),
            replica_b_valid             => voter_valid(1),
            replica_b_sequence_id       => adapted_sequence_id(1),
            replica_b_data              => adapted_data(1),
            replica_c_valid             => voter_valid(2),
            replica_c_sequence_id       => adapted_sequence_id(2),
            replica_c_data              => adapted_data(2),
            replica_d_valid             => '0',
            replica_d_sequence_id       => (others => '0'),
            replica_d_data              => (others => '0'),
            selected_result_valid       => selected_result_valid,
            selected_result_sequence_id => selected_result_sequence_id,
            selected_result_data        => selected_result_data,
            agreement_mask              => agreement_mask,
            outlier_id_valid            => voter_outlier_valid,
            outlier_id                  => voter_outlier_id
        );

    u_mismatch_monitor : entity work.mismatch_monitor
        generic map (
            MISMATCH_PERSISTENCE => M
        )
        port map (
            clk                       => clk,
            rst_n                     => rst_n,
            triplex_transaction_close => triplex_close,
            outlier_id_valid          => voter_outlier_valid,
            outlier_id                => voter_outlier_id,
            a_mismatch_count          => mismatch_a_count,
            b_mismatch_count          => mismatch_b_count,
            c_mismatch_count          => mismatch_c_count,
            isolation_request         => isolation_request,
            isolation_replica_id      => isolation_replica_id
        );

    u_management_unit : entity work.management_unit
        port map (
            clk                          => clk,
            rst_n                        => rst_n,
            transaction_close            => transaction_close,
            agreement_mask               => agreement_mask,
            outlier_id_valid             => voter_outlier_valid,
            outlier_id                   => voter_outlier_id,
            isolation_request            => isolation_request,
            isolation_replica_id         => isolation_replica_id,
            standby_qualification_active => '0',
            promotion_request            => '0',
            system_mode                  => system_mode,
            active_replica_mask          => active_mask,
            suspect_replica_mask         => suspect_mask,
            isolated_replica_mask        => isolated_mask,
            standby_ready                => open
        );

    u_response_supervisor : entity work.response_supervisor
        port map (
            clk                          => clk,
            rst_n                        => rst_n,
            transaction_close           => transaction_close,
            transaction_sequence_id     => captured_sequence_id,
            selected_result_valid        => selected_result_valid,
            selected_result_sequence_id  => selected_result_sequence_id,
            selected_result_data         => selected_result_data,
            current_system_mode          => system_mode,
            isolation_request            => isolation_request,
            promotion_request            => '0',
            outlier_id_valid             => voter_outlier_valid,
            outlier_id                   => voter_outlier_id,
            response_ready               => response_ready,
            response_valid               => response_valid,
            response_sequence_id         => response_sequence_id,
            result_valid                 => result_valid,
            result_data                  => result_data,
            result_quality               => result_quality,
            diagnostic_event             => diagnostic_event,
            outlier_id_valid_out         => outlier_id_valid_out,
            outlier_id_out               => outlier_id_out
        );

    clock_generator : process
    begin
        while simulation_done = '0' loop
            wait on simulation_done for 5 ns;
            exit when simulation_done = '1';
            clk <= not clk;
        end loop;
        wait;
    end process clock_generator;

    stimulus : process
        variable cycle_count                 : natural := 0;
        variable first_rising_seen           : boolean := false;
        variable reset_initialised           : boolean := false;
        variable transaction_count           : natural := 0;
        variable replica_record_count        : natural := 0;
        variable event_count                 : natural := 0;
        variable event_index_count           : natural := 0;
        variable observation_count           : natural := 0;
        variable next_fault_event_id         : natural := 0;
        variable activation_count            : natural := 0;
        variable restoration_count           : natural := 0;
        variable request_accept_event_count  : natural := 0;
        variable isolation_event_count       : natural := 0;
        variable sensitivity_window_isolations : natural := 0;
        variable reset_abort_event_count     : natural := 0;
        variable reset_termination_count     : natural := 0;
        variable reset_assertion_event_count : natural := 0;
        variable reset_abort_transaction_index : natural := 0;
        variable transactions                : transaction_buffer_t;
        variable replica_records             : replica_record_buffer_t;
        variable events                      : event_buffer_t;
        variable active_fault                : boolean_array_t :=
            (others => false);
        variable active_fault_ids            : fault_id_array_t := (others => 0);
        variable active_fault_profiles       : fault_profile_array_t :=
            NORMAL_PROFILES;
        variable transaction_fault_ids       : fault_id_array_t := (others => 0);
        variable transaction_fault_profiles  : fault_profile_array_t :=
            NORMAL_PROFILES;
        variable transition_fault_ids        : fault_id_array_t := (others => 0);
        variable transition_fault_profiles   : fault_profile_array_t :=
            NORMAL_PROFILES;
        variable accepted_profiles           : fault_profile_array_t;
        variable transaction_value           : transaction_record_t;
        variable replica_value               : replica_record_t;
        variable event_value                 : event_record_t;
        variable profile_set                 : fault_profile_array_t :=
            NORMAL_PROFILES;
        variable sequence_value              : std_logic_vector(15 downto 0);
        variable expected_golden             : std_logic_vector(15 downto 0);
        variable expected_lane_valid         : std_logic;
        variable expected_lane_sequence      : std_logic_vector(15 downto 0);
        variable expected_lane_data          : std_logic_vector(15 downto 0);
        variable response_data_expected      : std_logic_vector(15 downto 0);
        variable saved_fault_event_id        : natural;
        variable previous_fault_event_id     : natural;
        variable episode_count               : natural := 0;
        variable current_target              : lane_index_t;
        variable current_outlier_id          : std_logic_vector(1 downto 0);
        variable expected_active_mask        : std_logic_vector(3 downto 0);
        variable expected_isolated_mask      : std_logic_vector(3 downto 0);
        variable expected_suspect_mask       : std_logic_vector(3 downto 0);
        variable derive_window_vote          : boolean := false;
        variable state_association_ids       : fault_id_array_t;
        variable state_association_profiles  : fault_profile_array_t;
        file transactions_file              : text;
        file replica_records_file           : text;
        file events_file                    : text;
        variable transactions_open_status  : file_open_status;
        variable replica_open_status       : file_open_status;
        variable events_open_status        : file_open_status;
        variable output_line               : line;
        variable first_field               : boolean;

        procedure advance_rising_edge is
        begin
            wait until rising_edge(clk);
            if first_rising_seen then
                cycle_count := cycle_count + 1;
            else
                cycle_count := 0;
                first_rising_seen := true;
            end if;
        end procedure advance_rising_edge;

        procedure append_event_row(constant value : in event_record_t) is
        begin
            assert event_count < MAX_EVENTS
                report "B2 event buffer capacity exceeded"
                severity failure;
            event_count := event_count + 1;
            event_index_count := event_index_count + 1;
            event_value := value;
            event_value.event_index := event_index_count;
            events(event_count) := event_value;
        end procedure append_event_row;

        procedure emit_event(
            constant kind_value : in event_kind_t;
            constant event_cycle : in natural;
            constant event_transaction : in natural;
            constant event_time : in time;
            constant phase_value : in edge_phase_t;
            constant fault_id : in natural;
            constant lane_value : in optional_lane_index_t;
            constant profile_value : in fault_profile_t;
            constant has_response_sequence : in boolean;
            constant response_sequence : in std_logic_vector(15 downto 0);
            constant has_outlier : in boolean;
            constant raw_outlier : in std_logic_vector(1 downto 0)
        ) is
            variable record_value : event_record_t;
        begin
            observation_count := observation_count + 1;
            record_value := EMPTY_EVENT;
            record_value.observation_id := observation_count;
            record_value.fault_event_id := fault_id;
            record_value.cycle_index := event_cycle;
            record_value.transaction_index := event_transaction;
            record_value.simulation_time := event_time;
            record_value.edge_phase := phase_value;
            record_value.event_kind := kind_value;
            record_value.replica_index := lane_value;
            record_value.fault_profile := profile_value;
            record_value.has_response_sequence := has_response_sequence;
            record_value.response_sequence_id := response_sequence;
            record_value.has_reported_outlier := has_outlier;
            record_value.reported_outlier_id := raw_outlier;
            append_event_row(record_value);
        end procedure emit_event;

        procedure emit_unassociated_event(
            constant kind_value : in event_kind_t;
            constant event_cycle : in natural;
            constant event_transaction : in natural;
            constant event_time : in time;
            constant phase_value : in edge_phase_t
        ) is
        begin
            emit_event(
                kind_value,
                event_cycle,
                event_transaction,
                event_time,
                phase_value,
                0,
                -1,
                NORMAL_PROFILE,
                false,
                (others => '0'),
                false,
                "00"
            );
        end procedure emit_unassociated_event;

        procedure emit_associated_observation(
            constant kind_value : in event_kind_t;
            constant event_cycle : in natural;
            constant event_transaction : in natural;
            constant event_time : in time;
            constant phase_value : in edge_phase_t;
            constant association_ids : in fault_id_array_t;
            constant association_profiles : in fault_profile_array_t;
            constant has_response_sequence : in boolean;
            constant response_sequence : in std_logic_vector(15 downto 0);
            constant has_outlier : in boolean;
            constant raw_outlier : in std_logic_vector(1 downto 0)
        ) is
            variable has_association : boolean := false;
            variable record_value : event_record_t;
            variable observation_id_value : natural;
        begin
            observation_count := observation_count + 1;
            observation_id_value := observation_count;
            for lane in lane_index_t loop
                if association_ids(lane) /= 0 then
                    has_association := true;
                    record_value := EMPTY_EVENT;
                    record_value.observation_id := observation_id_value;
                    record_value.fault_event_id := association_ids(lane);
                    record_value.cycle_index := event_cycle;
                    record_value.transaction_index := event_transaction;
                    record_value.simulation_time := event_time;
                    record_value.edge_phase := phase_value;
                    record_value.event_kind := kind_value;
                    record_value.replica_index := lane;
                    record_value.fault_profile := association_profiles(lane);
                    record_value.has_response_sequence :=
                        has_response_sequence;
                    record_value.response_sequence_id := response_sequence;
                    record_value.has_reported_outlier := has_outlier;
                    record_value.reported_outlier_id := raw_outlier;
                    if kind_value = EVENT_RESET_ABORT then
                        record_value.detail_code :=
                            DETAIL_RESET_BEFORE_PRODUCTION;
                    end if;
                    append_event_row(record_value);
                end if;
            end loop;
            if not has_association then
                record_value := EMPTY_EVENT;
                record_value.observation_id := observation_id_value;
                record_value.cycle_index := event_cycle;
                record_value.transaction_index := event_transaction;
                record_value.simulation_time := event_time;
                record_value.edge_phase := phase_value;
                record_value.event_kind := kind_value;
                record_value.has_response_sequence :=
                    has_response_sequence;
                record_value.response_sequence_id := response_sequence;
                record_value.has_reported_outlier := has_outlier;
                record_value.reported_outlier_id := raw_outlier;
                append_event_row(record_value);
            end if;
        end procedure emit_associated_observation;

        procedure emit_state_observation(
            constant kind_value : in event_kind_t;
            constant event_cycle : in natural;
            constant event_transaction : in natural;
            constant event_time : in time;
            constant phase_value : in edge_phase_t;
            constant association_ids : in fault_id_array_t;
            constant association_profiles : in fault_profile_array_t;
            constant before_mode : in system_mode_t;
            constant after_mode : in system_mode_t;
            constant before_active : in std_logic_vector(3 downto 0);
            constant after_active : in std_logic_vector(3 downto 0);
            constant before_suspect : in std_logic_vector(3 downto 0);
            constant after_suspect : in std_logic_vector(3 downto 0);
            constant before_isolated : in std_logic_vector(3 downto 0);
            constant after_isolated : in std_logic_vector(3 downto 0)
        ) is
            variable has_association : boolean := false;
            variable record_value : event_record_t;
            variable observation_id_value : natural;
            variable detail_value : detail_code_t := DETAIL_NA;
        begin
            observation_count := observation_count + 1;
            observation_id_value := observation_count;
            if before_active /= after_active or
               before_suspect /= after_suspect or
               before_isolated /= after_isolated then
                detail_value := DETAIL_MODE_AND_MASK_CHANGED;
            end if;
            for lane in lane_index_t loop
                if association_ids(lane) /= 0 then
                    has_association := true;
                    record_value := EMPTY_EVENT;
                    record_value.observation_id := observation_id_value;
                    record_value.fault_event_id := association_ids(lane);
                    record_value.cycle_index := event_cycle;
                    record_value.transaction_index := event_transaction;
                    record_value.simulation_time := event_time;
                    record_value.edge_phase := phase_value;
                    record_value.event_kind := kind_value;
                    record_value.replica_index := lane;
                    record_value.fault_profile := association_profiles(lane);
                    record_value.has_state_snapshot := true;
                    record_value.mode_before := before_mode;
                    record_value.mode_after := after_mode;
                    record_value.active_mask_before := before_active;
                    record_value.active_mask_after := after_active;
                    record_value.suspect_mask_before := before_suspect;
                    record_value.suspect_mask_after := after_suspect;
                    record_value.isolated_mask_before := before_isolated;
                    record_value.isolated_mask_after := after_isolated;
                    record_value.detail_code := detail_value;
                    append_event_row(record_value);
                end if;
            end loop;
            if not has_association then
                record_value := EMPTY_EVENT;
                record_value.observation_id := observation_id_value;
                record_value.cycle_index := event_cycle;
                record_value.transaction_index := event_transaction;
                record_value.simulation_time := event_time;
                record_value.edge_phase := phase_value;
                record_value.event_kind := kind_value;
                record_value.has_state_snapshot := true;
                record_value.mode_before := before_mode;
                record_value.mode_after := after_mode;
                record_value.active_mask_before := before_active;
                record_value.active_mask_after := after_active;
                record_value.suspect_mask_before := before_suspect;
                record_value.suspect_mask_after := after_suspect;
                record_value.isolated_mask_before := before_isolated;
                record_value.isolated_mask_after := after_isolated;
                record_value.detail_code := detail_value;
                append_event_row(record_value);
            end if;
        end procedure emit_state_observation;

        procedure observe_adapted_valid is
        begin
            for lane in lane_index_t loop
                if not replica_records(
                       replica_slot(transaction_count, lane)
                   ).adapted_valid_asserted and adapted_valid(lane) = '1' then
                    replica_records(
                        replica_slot(transaction_count, lane)
                    ).adapted_valid_asserted := true;
                    replica_records(
                        replica_slot(transaction_count, lane)
                    ).adapted_valid_assert_cycle := cycle_count;
                    emit_event(
                        EVENT_ADAPTED_VALID_ASSERT,
                        cycle_count,
                        transaction_count,
                        now,
                        EDGE_POST_RISING_SETTLED,
                        transaction_fault_ids(lane),
                        lane,
                        transaction_fault_profiles(lane),
                        false,
                        (others => '0'),
                        false,
                        "00"
                    );
                end if;
            end loop;
        end procedure observe_adapted_valid;

        procedure reset_b2_system is
            variable before_mode : system_mode_t;
            variable before_active : std_logic_vector(3 downto 0);
            variable before_suspect : std_logic_vector(3 downto 0);
            variable before_isolated : std_logic_vector(3 downto 0);
            variable after_mode : system_mode_t;
            variable after_active : std_logic_vector(3 downto 0);
            variable after_suspect : std_logic_vector(3 downto 0);
            variable after_isolated : std_logic_vector(3 downto 0);
            variable no_fault_ids : fault_id_array_t := (others => 0);
            variable no_fault_profiles : fault_profile_array_t :=
                NORMAL_PROFILES;
        begin
            for lane in lane_index_t loop
                assert not active_fault(lane)
                    report "B2 reset requested before fault-profile restoration"
                    severity failure;
            end loop;

            before_mode := system_mode;
            before_active := active_mask;
            before_suspect := suspect_mask;
            before_isolated := isolated_mask;
            wait until falling_edge(clk);
            rst_n <= '0';
            emit_unassociated_event(
                EVENT_RESET_ASSERTED,
                cycle_count,
                0,
                now,
                EDGE_FALLING
            );
            advance_rising_edge;
            wait for 1 ns;
            after_mode := system_mode;
            after_active := active_mask;
            after_suspect := suspect_mask;
            after_isolated := isolated_mask;
            if reset_initialised and
               (before_mode /= after_mode or before_active /= after_active or
                before_suspect /= after_suspect or
                before_isolated /= after_isolated) then
                emit_state_observation(
                    EVENT_MODE_TRANSITION,
                    cycle_count,
                    0,
                    now,
                    EDGE_POST_RISING_SETTLED,
                    no_fault_ids,
                    no_fault_profiles,
                    before_mode,
                    after_mode,
                    before_active,
                    after_active,
                    before_suspect,
                    after_suspect,
                    before_isolated,
                    after_isolated
                );
            end if;
            reset_initialised := true;
            assert after_mode = MODE_INITIALISING and
                   after_active = INITIAL_ACTIVE_MASK and
                   after_suspect = "0000" and after_isolated = "0000"
                report "B2 synchronous reset did not restore the initial state"
                severity failure;

            wait until falling_edge(clk);
            rst_n <= '1';
            emit_unassociated_event(
                EVENT_RESET_DEASSERTED,
                cycle_count,
                0,
                now,
                EDGE_FALLING
            );
            wait for 1 ns;
            before_mode := system_mode;
            before_active := active_mask;
            before_suspect := suspect_mask;
            before_isolated := isolated_mask;
            advance_rising_edge;
            wait for 1 ns;
            after_mode := system_mode;
            after_active := active_mask;
            after_suspect := suspect_mask;
            after_isolated := isolated_mask;
            if before_mode /= after_mode or before_active /= after_active or
               before_suspect /= after_suspect or
               before_isolated /= after_isolated then
                emit_state_observation(
                    EVENT_MODE_TRANSITION,
                    cycle_count,
                    0,
                    now,
                    EDGE_POST_RISING_SETTLED,
                    no_fault_ids,
                    no_fault_profiles,
                    before_mode,
                    after_mode,
                    before_active,
                    after_active,
                    before_suspect,
                    after_suspect,
                    before_isolated,
                    after_isolated
                );
            end if;
            assert after_mode = MODE_TRIPLEX_NOMINAL and
                   after_active = INITIAL_ACTIVE_MASK and
                   after_suspect = "0000" and after_isolated = "0000"
                report "B2 reset release did not return to nominal triplex"
                severity failure;
        end procedure reset_b2_system;

        procedure submit_reset_abort_case is
            variable accepted_sample : std_logic_vector(15 downto 0);
            variable accepted_sequence : std_logic_vector(15 downto 0);
            variable accepted_golden : std_logic_vector(15 downto 0);
            variable abort_target_profile : fault_profile_t :=
                data_profile(x"0001");
            variable abort_ids : fault_id_array_t := (others => 0);
            variable abort_profiles : fault_profile_array_t := NORMAL_PROFILES;
            variable before_mode : system_mode_t;
            variable before_active : std_logic_vector(3 downto 0);
            variable before_suspect : std_logic_vector(3 downto 0);
            variable before_isolated : std_logic_vector(3 downto 0);
            variable accepted_profile : fault_profile_t;
            variable reset_sampling_cycle : natural;
            variable reset_sampling_time : time;
            variable reset_assertion_time : time;
        begin
            wait until falling_edge(clk);
            assert sample_ready = '1' and response_valid = '0' and
                   response_ready = '0' and rst_n = '1'
                report "B2 reset-abort request was not offered in the idle state"
                severity failure;

            profile_set := NORMAL_PROFILES;
            profile_set(0) := abort_target_profile;
            for lane in lane_index_t loop
                fault_enable(lane) <= profile_set(lane).enabled;
                fault_type(lane) <= profile_set(lane).fault_type;
                data_xor_mask(lane) <= profile_set(lane).data_xor_mask;
                sequence_xor_mask(lane) <=
                    profile_set(lane).sequence_xor_mask;
                delay_cycles(lane) <= profile_set(lane).delay_cycles;
            end loop;
            accepted_sample := x"5A01";
            sample_data <= accepted_sample;
            sample_sequence_id <= std_logic_vector(
                to_unsigned(16#B000# + transaction_count + 1, 16)
            );
            sample_valid <= '1';
            wait for 1 ns;
            assert request_accept = '1' and sample_ready = '1'
                report "B2 reset-abort request was not ready for acceptance"
                severity failure;

            advance_rising_edge;
            accepted_sequence := sample_sequence_id;
            accepted_golden := golden_result(accepted_sample, CAL_OFFSET);
            assert rst_n = '1' and request_accept = '1'
                report "B2 reset-abort request was not accepted"
                severity failure;

            transaction_count := transaction_count + 1;
            reset_abort_transaction_index := transaction_count;
            transaction_value := EMPTY_TRANSACTION;
            transaction_value.transaction_index := transaction_count;
            transaction_value.accepted_cycle := cycle_count;
            transaction_value.request_sequence_id := accepted_sequence;
            transaction_value.accepted_sample := accepted_sample;
            transaction_value.golden_result_value := accepted_golden;
            transaction_value.terminal_status := TX_OPEN;
            transactions(transaction_count) := transaction_value;
            emit_unassociated_event(
                EVENT_REQUEST_ACCEPT,
                cycle_count,
                transaction_count,
                now,
                EDGE_PRE_RISING
            );

            transaction_fault_ids := (others => 0);
            transaction_fault_profiles := NORMAL_PROFILES;
            next_fault_event_id := next_fault_event_id + 1;
            assert next_fault_event_id < MAX_EVENTS
                report "B2 fault-event ID capacity exceeded"
                severity failure;
            active_fault(0) := true;
            active_fault_ids(0) := next_fault_event_id;
            active_fault_profiles(0) := abort_target_profile;
            transaction_fault_ids(0) := next_fault_event_id;
            transaction_fault_profiles(0) := abort_target_profile;
            activation_count := activation_count + 1;
            episode_count := episode_count + 1;
            emit_event(
                EVENT_FAULT_ACTIVATION,
                cycle_count,
                transaction_count,
                now,
                EDGE_PRE_RISING,
                next_fault_event_id,
                0,
                abort_target_profile,
                false,
                (others => '0'),
                false,
                "00"
            );

            sample_valid <= '0';
            wait for 1 ns;
            assert captured_sample_data = accepted_sample and
                   captured_sequence_id = accepted_sequence
                report "B2 reset-abort capture did not settle"
                severity failure;

            for lane in lane_index_t loop
                accepted_profile := profile_set(lane);
                expected_lane_valid := '1';
                expected_lane_sequence := accepted_sequence;
                expected_lane_data := accepted_golden;
                if lane = 0 then
                    expected_lane_data := accepted_golden xor x"0001";
                end if;
                assert raw_valid(lane) = '1' and
                       raw_sequence_id(lane) = accepted_sequence and
                       raw_data(lane) = accepted_golden
                    report "B2 reset-abort raw replica record is incorrect"
                    severity failure;
                assert adapted_valid(lane) = expected_lane_valid and
                       adapted_sequence_id(lane) = expected_lane_sequence and
                       adapted_data(lane) = expected_lane_data
                    report "B2 reset-abort adapted replica record is incorrect"
                    severity failure;

                replica_record_count := replica_record_count + 1;
                replica_value := EMPTY_REPLICA_RECORD;
                replica_value.transaction_index := transaction_count;
                replica_value.request_sequence_id := accepted_sequence;
                replica_value.replica_index := lane;
                if lane = 0 then
                    replica_value.fault_event_id := next_fault_event_id;
                else
                    replica_value.fault_event_id := 0;
                end if;
                replica_value.commanded_profile := accepted_profile;
                replica_value.raw_valid := raw_valid(lane);
                replica_value.raw_sequence_id := raw_sequence_id(lane);
                replica_value.raw_data := raw_data(lane);
                replica_value.adapted_valid := adapted_valid(lane);
                replica_value.adapted_sequence_id := adapted_sequence_id(lane);
                replica_value.adapted_data := adapted_data(lane);
                replica_value.record_sample_cycle := cycle_count;
                replica_records(replica_slot(transaction_count, lane)) :=
                    replica_value;
            end loop;
            observe_adapted_valid;

            before_mode := system_mode;
            before_active := active_mask;
            before_suspect := suspect_mask;
            before_isolated := isolated_mask;

            assert transaction_pending = '1' and
                   response_valid = '0' and
                   response_ready = '0' and rst_n = '1'
                report "B2 reset-abort precondition is not an outstanding request"
                severity failure;

            wait until falling_edge(clk);
            rst_n <= '0';
            reset_assertion_time := now;
            emit_associated_observation(
                EVENT_RESET_ASSERTED,
                cycle_count,
                transaction_count,
                reset_assertion_time,
                EDGE_FALLING,
                transaction_fault_ids,
                transaction_fault_profiles,
                false,
                (others => '0'),
                false,
                "00"
            );

            advance_rising_edge;
            reset_sampling_cycle := cycle_count;
            reset_sampling_time := now;
            assert rst_n = '0'
                report "B2 reset was not sampled low at the abort rising edge"
                severity failure;
            wait for 1 ns;
            assert transaction_close = '0' and response_valid = '0'
                report "B2 reset-abort request reached close or produced a response"
                severity failure;

            transactions(transaction_count).reset_aborted := true;
            transactions(transaction_count).reset_abort_cycle := cycle_count;
            transactions(transaction_count).terminal_status :=
                TX_RESET_ABORTED_BEFORE_PRODUCTION;
            transactions(transaction_count).close_observed := false;
            abort_ids := (others => 0);
            abort_profiles := NORMAL_PROFILES;
            abort_ids(0) := next_fault_event_id;
            abort_profiles(0) := abort_target_profile;

            assert system_mode = MODE_INITIALISING and
                   active_mask = INITIAL_ACTIVE_MASK and
                   suspect_mask = "0000" and isolated_mask = "0000"
                report "B2 reset-abort did not restore the initial management state"
                severity failure;
            emit_state_observation(
                EVENT_MODE_TRANSITION,
                reset_sampling_cycle,
                transaction_count,
                now,
                EDGE_POST_RISING_SETTLED,
                abort_ids,
                abort_profiles,
                before_mode,
                system_mode,
                before_active,
                active_mask,
                before_suspect,
                suspect_mask,
                before_isolated,
                isolated_mask
            );
            emit_event(
                EVENT_FAULT_RESET_TERMINATION,
                reset_sampling_cycle,
                transaction_count,
                reset_sampling_time,
                EDGE_PRE_RISING,
                next_fault_event_id,
                0,
                abort_target_profile,
                false,
                (others => '0'),
                false,
                "00"
            );
            emit_associated_observation(
                EVENT_RESET_ABORT,
                reset_sampling_cycle,
                transaction_count,
                reset_sampling_time,
                EDGE_PRE_RISING,
                abort_ids,
                abort_profiles,
                false,
                (others => '0'),
                false,
                "00"
            );

            active_fault(0) := false;
            active_fault_ids(0) := 0;
            active_fault_profiles(0) := NORMAL_PROFILE;

            wait until falling_edge(clk);
            rst_n <= '1';
            emit_unassociated_event(
                EVENT_RESET_DEASSERTED,
                cycle_count,
                transaction_count,
                now,
                EDGE_FALLING
            );
            advance_rising_edge;
            wait for 1 ns;
            assert system_mode = MODE_TRIPLEX_NOMINAL and
                   active_mask = INITIAL_ACTIVE_MASK and
                   suspect_mask = "0000" and isolated_mask = "0000"
                report "B2 reset release did not return to nominal triplex"
                severity failure;
        end procedure submit_reset_abort_case;

        procedure submit_transaction(
            constant sample_value : in std_logic_vector(15 downto 0);
            constant requested_profiles : in fault_profile_array_t;
            constant expected_valid : in std_logic;
            constant expected_data : in std_logic_vector(15 downto 0);
            constant expected_quality : in result_quality_t;
            constant expected_diagnostic : in std_logic;
            constant expected_outlier_valid : in std_logic;
            constant expected_outlier_id : in std_logic_vector(1 downto 0)
        ) is
            variable accepted_sample : std_logic_vector(15 downto 0);
            variable accepted_sequence : std_logic_vector(15 downto 0);
            variable captured_profile : fault_profile_t;
            variable lane_fault_id : natural;
            variable accepted_golden : std_logic_vector(15 downto 0);
            variable response_ids_copy : fault_id_array_t;
            variable response_profiles_copy : fault_profile_array_t;
            variable target_state_ids : fault_id_array_t;
            variable target_state_profiles : fault_profile_array_t;
            variable lane_isolated : boolean;
            variable effective_diagnostic : std_logic;
            variable effective_outlier_valid : std_logic;
            variable effective_outlier_id : std_logic_vector(1 downto 0);
            variable effective_quality : result_quality_t;
        begin
            effective_diagnostic := expected_diagnostic;
            effective_outlier_valid := expected_outlier_valid;
            effective_outlier_id := expected_outlier_id;
            effective_quality := expected_quality;
            wait until falling_edge(clk);
            assert sample_ready = '1' and response_valid = '0' and
                   response_ready = '0' and rst_n = '1'
                report "B2 request offered before the previous handshake completed"
                severity failure;

            for lane in lane_index_t loop
                fault_enable(lane) <= requested_profiles(lane).enabled;
                fault_type(lane) <= requested_profiles(lane).fault_type;
                data_xor_mask(lane) <= requested_profiles(lane).data_xor_mask;
                sequence_xor_mask(lane) <=
                    requested_profiles(lane).sequence_xor_mask;
                delay_cycles(lane) <= requested_profiles(lane).delay_cycles;
            end loop;
            sample_data <= sample_value;
            sample_sequence_id <= std_logic_vector(
                to_unsigned(16#B000# + transaction_count + 1, 16)
            );
            sample_valid <= '1';
            wait for 1 ns;
            assert request_accept = '1' and sample_ready = '1'
                report "B2 request was not ready for acceptance"
                severity failure;
            for lane in lane_index_t loop
                assert fault_enable(lane) = requested_profiles(lane).enabled and
                       fault_type(lane) = requested_profiles(lane).fault_type and
                       data_xor_mask(lane) =
                           requested_profiles(lane).data_xor_mask and
                       sequence_xor_mask(lane) =
                           requested_profiles(lane).sequence_xor_mask and
                       delay_cycles(lane) =
                           requested_profiles(lane).delay_cycles
                    report "B2 adapter controls were not set before acceptance"
                    severity failure;
            end loop;

            advance_rising_edge;
            assert rst_n = '1' and sample_valid = '1' and
                   sample_ready = '1' and request_accept = '1' and
                   sample_data = sample_value
                report "B2 request was not accepted at its rising edge"
                severity failure;
            accepted_sample := sample_data;
            accepted_sequence := sample_sequence_id;
            accepted_golden := golden_result(accepted_sample, CAL_OFFSET);
            assert transaction_count < MAX_TRANSACTIONS
                report "B2 transaction buffer capacity exceeded"
                severity failure;
            transaction_count := transaction_count + 1;
            transaction_value := EMPTY_TRANSACTION;
            transaction_value.transaction_index := transaction_count;
            transaction_value.accepted_cycle := cycle_count;
            transaction_value.request_sequence_id := accepted_sequence;
            transaction_value.accepted_sample := accepted_sample;
            transaction_value.golden_result_value := accepted_golden;
            transaction_value.terminal_status := TX_OPEN;
            transactions(transaction_count) := transaction_value;
            emit_unassociated_event(
                EVENT_REQUEST_ACCEPT,
                cycle_count,
                transaction_count,
                now,
                EDGE_PRE_RISING
            );

            transaction_fault_ids := (others => 0);
            transaction_fault_profiles := NORMAL_PROFILES;
            transition_fault_ids := (others => 0);
            transition_fault_profiles := NORMAL_PROFILES;
            for lane in lane_index_t loop
                captured_profile.enabled := fault_enable(lane);
                captured_profile.fault_type := fault_type(lane);
                captured_profile.data_xor_mask := data_xor_mask(lane);
                captured_profile.sequence_xor_mask :=
                    sequence_xor_mask(lane);
                captured_profile.delay_cycles := delay_cycles(lane);
                accepted_profiles(lane) := captured_profile;
                assert same_profile(captured_profile, requested_profiles(lane))
                    report "B2 accepted adapter profile differs from its command"
                    severity failure;

                lane_fault_id := 0;
                if active_fault(lane) then
                    if is_normal_profile(captured_profile) then
                        lane_fault_id := active_fault_ids(lane);
                        emit_event(
                            EVENT_FAULT_RESTORATION,
                            cycle_count,
                            transaction_count,
                            now,
                            EDGE_PRE_RISING,
                            lane_fault_id,
                            lane,
                            active_fault_profiles(lane),
                            false,
                            (others => '0'),
                            false,
                            "00"
                        );
                        restoration_count := restoration_count + 1;
                        transition_fault_ids(lane) := lane_fault_id;
                        transition_fault_profiles(lane) :=
                            active_fault_profiles(lane);
                        active_fault(lane) := false;
                        active_fault_ids(lane) := 0;
                        active_fault_profiles(lane) := NORMAL_PROFILE;
                        lane_fault_id := 0;
                    else
                        assert same_profile(
                                   captured_profile,
                                   active_fault_profiles(lane)
                               )
                            report "B2 fault profile changed without normal restoration"
                            severity failure;
                        lane_fault_id := active_fault_ids(lane);
                    end if;
                elsif not is_normal_profile(captured_profile) then
                    assert next_fault_event_id < MAX_EVENTS
                        report "B2 fault-event ID capacity exceeded"
                        severity failure;
                    next_fault_event_id := next_fault_event_id + 1;
                    lane_fault_id := next_fault_event_id;
                    active_fault(lane) := true;
                    active_fault_ids(lane) := lane_fault_id;
                    active_fault_profiles(lane) := captured_profile;
                    emit_event(
                        EVENT_FAULT_ACTIVATION,
                        cycle_count,
                        transaction_count,
                        now,
                        EDGE_PRE_RISING,
                        lane_fault_id,
                        lane,
                        captured_profile,
                        false,
                        (others => '0'),
                        false,
                        "00"
                    );
                    activation_count := activation_count + 1;
                    episode_count := episode_count + 1;
                end if;

                transaction_fault_ids(lane) := lane_fault_id;
                if lane_fault_id /= 0 then
                    transition_fault_ids(lane) := lane_fault_id;
                    transaction_fault_profiles(lane) := captured_profile;
                    transition_fault_profiles(lane) := captured_profile;
                end if;
            end loop;

            assert replica_record_count + LANE_COUNT <= MAX_REPLICA_RECORDS
                report "B2 replica-record buffer capacity exceeded"
                severity failure;
            sample_valid <= '0';
            wait for 1 ns;
            assert captured_sample_data = accepted_sample and
                   captured_sequence_id = accepted_sequence
                report "B2 captured request did not settle"
                severity failure;

            for lane in lane_index_t loop
                assert raw_valid(lane) = '1' and
                       raw_sequence_id(lane) = accepted_sequence and
                       raw_data(lane) = accepted_golden
                    report "B2 raw processing-replica sample is incorrect"
                    severity failure;
                expected_lane_valid := '1';
                expected_lane_sequence := accepted_sequence;
                expected_lane_data := accepted_golden;
                if accepted_profiles(lane).delay_cycles > 0 then
                    expected_lane_valid := '0';
                end if;
                if accepted_profiles(lane).enabled = '1' then
                    case accepted_profiles(lane).fault_type is
                        when DATA_FAULT_TYPE =>
                            expected_lane_data :=
                                accepted_golden xor
                                accepted_profiles(lane).data_xor_mask;
                        when SUPPRESS_FAULT_TYPE =>
                            expected_lane_valid := '0';
                        when STALE_FAULT_TYPE =>
                            expected_lane_sequence :=
                                accepted_sequence xor
                                accepted_profiles(lane).sequence_xor_mask;
                        when others =>
                            null;
                    end case;
                end if;
                assert adapted_valid(lane) = expected_lane_valid and
                       adapted_sequence_id(lane) = expected_lane_sequence and
                       adapted_data(lane) = expected_lane_data
                    report "B2 initial adapted sample differs from its accepted profile"
                    severity failure;

                replica_record_count := replica_record_count + 1;
                replica_value := EMPTY_REPLICA_RECORD;
                replica_value.transaction_index := transaction_count;
                replica_value.request_sequence_id := accepted_sequence;
                replica_value.replica_index := lane;
                replica_value.fault_event_id := transaction_fault_ids(lane);
                replica_value.commanded_profile := accepted_profiles(lane);
                replica_value.raw_valid := raw_valid(lane);
                replica_value.raw_sequence_id := raw_sequence_id(lane);
                replica_value.raw_data := raw_data(lane);
                replica_value.adapted_valid := adapted_valid(lane);
                replica_value.adapted_sequence_id := adapted_sequence_id(lane);
                replica_value.adapted_data := adapted_data(lane);
                replica_value.record_sample_cycle := cycle_count;
                replica_records(replica_slot(transaction_count, lane)) :=
                    replica_value;
            end loop;
            assert replica_record_count = transaction_count * LANE_COUNT
                report "B2 must create exactly three replica rows per request"
                severity failure;

            observe_adapted_valid;
            loop
                advance_rising_edge;
                if transaction_close = '1' then
                    if derive_window_vote then
                        assert adapted_valid(1) = '1' and
                               adapted_valid(2) = '1' and
                               adapted_sequence_id(1) = accepted_sequence and
                               adapted_sequence_id(2) = accepted_sequence and
                               adapted_data(1) = accepted_golden and
                               adapted_data(2) = accepted_golden
                            report "B2 sensitivity window lost the matching B/C pair at close"
                            severity failure;
                        if adapted_valid(0) = '1' and
                           adapted_sequence_id(0) = accepted_sequence and
                           adapted_data(0) = accepted_golden then
                            effective_diagnostic := '0';
                            effective_outlier_valid := '0';
                        else
                            effective_diagnostic := '1';
                            effective_outlier_valid := '1';
                            effective_outlier_id := "00";
                        end if;
                        if M = 1 and effective_outlier_valid = '1' then
                            effective_quality := RESULT_QUALITY_DEGRADED;
                        end if;
                    end if;
                    assert not transactions(transaction_count).close_observed
                        report "B2 observed duplicate transaction close"
                        severity failure;
                    transactions(transaction_count).close_observed := true;
                    transactions(transaction_count).close_cycle := cycle_count;
                    transactions(transaction_count).pre_close_mode :=
                        system_mode;
                    transactions(transaction_count).pre_close_active_mask :=
                        active_mask;
                    transactions(transaction_count).pre_close_suspect_mask :=
                        suspect_mask;
                    transactions(transaction_count).pre_close_isolated_mask :=
                        isolated_mask;
                end if;
                wait for 1 ns;
                observe_adapted_valid;
                exit when response_valid = '1';
            end loop;

            assert transactions(transaction_count).close_observed and
                   cycle_count = transactions(transaction_count).accepted_cycle + W and
                   cycle_count = transactions(transaction_count).close_cycle
                report "B2 response did not occur at configured W close"
                severity failure;
            assert not transactions(transaction_count).response_produced
                report "B2 observed duplicate response production"
                severity failure;
            assert response_sequence_id = accepted_sequence and
                   result_valid = expected_valid and
                   diagnostic_event = effective_diagnostic and
                   outlier_id_valid_out = effective_outlier_valid
                report "B2 response/diagnosis differs from directed expectation"
                severity failure;
            if expected_valid = '1' then
                assert expected_data = accepted_golden and
                       result_data = expected_data and
                result_quality = effective_quality
                    report "B2 voted result/quality is incorrect"
                    severity failure;
            else
                assert result_data = x"0000" and
                       result_quality = RESULT_QUALITY_INVALID
                    report "B2 invalid result fields are incorrect"
                    severity failure;
            end if;
            if effective_outlier_valid = '1' then
                assert outlier_id_out = effective_outlier_id
                    report "B2 reported the wrong unique outlier"
                    severity failure;
            end if;

            transactions(transaction_count).post_close_mode := system_mode;
            transactions(transaction_count).post_close_active_mask :=
                active_mask;
            transactions(transaction_count).post_close_suspect_mask :=
                suspect_mask;
            transactions(transaction_count).post_close_isolated_mask :=
                isolated_mask;
            transactions(transaction_count).response_produced := true;
            transactions(transaction_count).response_production_cycle :=
                cycle_count;
            transactions(transaction_count).response_sequence_id :=
                response_sequence_id;
            transactions(transaction_count).result_valid_value := result_valid;
            transactions(transaction_count).result_data_value := result_data;
            transactions(transaction_count).result_quality_value :=
                result_quality;
            transactions(transaction_count).diagnostic_event_value :=
                diagnostic_event;
            transactions(transaction_count).outlier_id_valid_value :=
                outlier_id_valid_out;
            transactions(transaction_count).outlier_id_value := outlier_id_out;

            response_ids_copy := transaction_fault_ids;
            response_profiles_copy := transaction_fault_profiles;
            emit_associated_observation(
                EVENT_RESPONSE_PRODUCTION,
                cycle_count,
                transaction_count,
                now,
                EDGE_POST_RISING_SETTLED,
                response_ids_copy,
                response_profiles_copy,
                true,
                response_sequence_id,
                false,
                "00"
            );
            if diagnostic_event = '1' then
                emit_associated_observation(
                    EVENT_DIAGNOSTIC_EVENT,
                    cycle_count,
                    transaction_count,
                    now,
                    EDGE_POST_RISING_SETTLED,
                    response_ids_copy,
                    response_profiles_copy,
                    true,
                    response_sequence_id,
                    false,
                    "00"
                );
            end if;
            if outlier_id_valid_out = '1' then
                emit_associated_observation(
                    EVENT_OUTLIER_REPORTED,
                    cycle_count,
                    transaction_count,
                    now,
                    EDGE_POST_RISING_SETTLED,
                    response_ids_copy,
                    response_profiles_copy,
                    true,
                    response_sequence_id,
                    true,
                    outlier_id_out
                );
            end if;

            lane_isolated := false;
            for lane in lane_index_t loop
                if transactions(transaction_count).pre_close_isolated_mask(lane) =
                       '0' and isolated_mask(lane) = '1' then
                    assert not lane_isolated
                        report "B2 isolated more than one replica at a close"
                        severity failure;
                    lane_isolated := true;
                    isolation_event_count := isolation_event_count + 1;
                    target_state_ids := (others => 0);
                    target_state_profiles := NORMAL_PROFILES;
                    target_state_ids(lane) := transition_fault_ids(lane);
                    target_state_profiles(lane) :=
                        transition_fault_profiles(lane);
                    emit_state_observation(
                        EVENT_ISOLATION_TRANSITION,
                        cycle_count,
                        transaction_count,
                        now,
                        EDGE_POST_RISING_SETTLED,
                        target_state_ids,
                        target_state_profiles,
                        transactions(transaction_count).pre_close_mode,
                        system_mode,
                        transactions(transaction_count).pre_close_active_mask,
                        active_mask,
                        transactions(transaction_count).pre_close_suspect_mask,
                        suspect_mask,
                        transactions(transaction_count).pre_close_isolated_mask,
                        isolated_mask
                    );
                end if;
            end loop;
            if transactions(transaction_count).pre_close_mode /= system_mode then
                emit_state_observation(
                    EVENT_MODE_TRANSITION,
                    cycle_count,
                    transaction_count,
                    now,
                    EDGE_POST_RISING_SETTLED,
                    transition_fault_ids,
                    transition_fault_profiles,
                    transactions(transaction_count).pre_close_mode,
                    system_mode,
                    transactions(transaction_count).pre_close_active_mask,
                    active_mask,
                    transactions(transaction_count).pre_close_suspect_mask,
                    suspect_mask,
                    transactions(transaction_count).pre_close_isolated_mask,
                    isolated_mask
                );
            end if;

            wait until falling_edge(clk);
            assert response_valid = '1'
                report "B2 held response_valid low before the handshake"
                severity failure;
            response_ready <= '1';
            advance_rising_edge;
            assert rst_n = '1' and response_valid = '1' and
                   response_ready = '1'
                report "B2 response handshake conditions were not met"
                severity failure;
            assert transactions(transaction_count).response_produced and
                   not transactions(transaction_count).response_handshake
                report "B2 handshake preceded production or was duplicated"
                severity failure;
            transactions(transaction_count).response_handshake := true;
            transactions(transaction_count).response_handshake_cycle :=
                cycle_count;
            transactions(transaction_count).terminal_status :=
                TX_RESPONSE_HANDSHAKEN;
            emit_associated_observation(
                EVENT_RESPONSE_HANDSHAKE,
                cycle_count,
                transaction_count,
                now,
                EDGE_PRE_RISING,
                response_ids_copy,
                response_profiles_copy,
                true,
                response_sequence_id,
                false,
                "00"
            );
            response_ready <= '0';
            wait for 1 ns;
            if SENSITIVITY_ONLY then
                observe_adapted_valid;
            end if;
            assert response_valid = '0' and sample_ready = '1'
                report "B2 response handshake did not release transaction"
                severity failure;
        end procedure submit_transaction;

        procedure run_isolation_case(constant target : in lane_index_t) is
            variable expected_active : std_logic_vector(3 downto 0);
            variable expected_isolated : std_logic_vector(3 downto 0);
            variable expected_suspect : std_logic_vector(3 downto 0);
            variable target_sequence_base : natural;
            variable previous_id : natural;
            variable expected_quality : result_quality_t;
        begin
            case target is
                when 0 =>
                    expected_active := "0110";
                    expected_isolated := "0001";
                    expected_suspect := "0000";
                    current_outlier_id := "00";
                    target_sequence_base := 16#6500#;
                when 1 =>
                    expected_active := "0101";
                    expected_isolated := "0010";
                    expected_suspect := "0000";
                    current_outlier_id := "01";
                    target_sequence_base := 16#6600#;
                when 2 =>
                    expected_active := "0011";
                    expected_isolated := "0100";
                    expected_suspect := "0000";
                    current_outlier_id := "10";
                    target_sequence_base := 16#6700#;
            end case;

            profile_set := NORMAL_PROFILES;
            profile_set(target) := data_profile(x"0001");
            previous_id := 0;
            for mismatch_index in 1 to M loop
                if mismatch_index < M then
                    expected_quality := RESULT_QUALITY_NOMINAL;
                else
                    expected_quality := RESULT_QUALITY_DEGRADED;
                end if;
                submit_transaction(
                    std_logic_vector(
                        to_unsigned(target_sequence_base + mismatch_index, 16)
                    ),
                    profile_set,
                    '1',
                    golden_result(
                        std_logic_vector(
                            to_unsigned(
                                target_sequence_base + mismatch_index,
                                16
                            )
                        ),
                        CAL_OFFSET
                    ),
                    expected_quality,
                    '1',
                    '1',
                    current_outlier_id
                );
                saved_fault_event_id :=
                    replica_records(
                        replica_slot(transaction_count, target)
                    ).fault_event_id;
                if mismatch_index = 1 then
                    previous_id := saved_fault_event_id;
                else
                    assert saved_fault_event_id = previous_id
                        report "Persistent B2 fault did not retain its event ID"
                        severity failure;
                end if;
                if mismatch_index < M then
                    assert transactions(transaction_count).
                               post_close_active_mask = INITIAL_ACTIVE_MASK and
                           transactions(transaction_count).
                               post_close_isolated_mask = "0000" and
                           transactions(transaction_count).
                               post_close_mode = MODE_TRIPLEX_SUSPECT
                        report "B2 isolated before the Mth unique-outlier close"
                        severity failure;
                else
                    assert transactions(transaction_count).
                               pre_close_active_mask = INITIAL_ACTIVE_MASK and
                           transactions(transaction_count).
                               post_close_active_mask = expected_active and
                           transactions(transaction_count).
                               post_close_isolated_mask = expected_isolated and
                           transactions(transaction_count).
                               post_close_suspect_mask = expected_suspect and
                           transactions(transaction_count).
                               post_close_mode = MODE_DEGRADED_DUPLEX and
                           transactions(transaction_count).result_data_value =
                               transactions(transaction_count).golden_result_value
                        report "B2 Mth response/state did not preserve pre-isolation vote semantics"
                        severity failure;
                end if;
            end loop;

            profile_set := NORMAL_PROFILES;
            submit_transaction(
                std_logic_vector(to_unsigned(target_sequence_base + 16, 16)),
                profile_set,
                '1',
                golden_result(
                    std_logic_vector(to_unsigned(target_sequence_base + 16, 16)),
                    CAL_OFFSET
                ),
                RESULT_QUALITY_DEGRADED,
                '0',
                '0',
                "00"
            );
            assert replica_records(
                       replica_slot(transaction_count, target)
                   ).fault_event_id = 0 and
                   transactions(transaction_count).pre_close_active_mask =
                       expected_active and
                   transactions(transaction_count).post_close_active_mask =
                       expected_active and
                   transactions(transaction_count).pre_close_isolated_mask =
                       expected_isolated and
                   transactions(transaction_count).post_close_isolated_mask =
                       expected_isolated
                report "B2 normal-profile restoration did not retain degraded duplex state"
                severity failure;
        end procedure run_isolation_case;

        procedure write_csv_outputs is
        begin
            file_open(
                transactions_open_status,
                transactions_file,
                OUTPUT_DIRECTORY & "/transactions.csv",
                write_mode
            );
            assert transactions_open_status = open_ok
                report "Unable to open B2 transactions.csv"
                severity failure;
            file_open(
                replica_open_status,
                replica_records_file,
                OUTPUT_DIRECTORY & "/replica_records.csv",
                write_mode
            );
            assert replica_open_status = open_ok
                report "Unable to open B2 replica_records.csv"
                severity failure;
            file_open(
                events_open_status,
                events_file,
                OUTPUT_DIRECTORY & "/events.csv",
                write_mode
            );
            assert events_open_status = open_ok
                report "Unable to open B2 events.csv"
                severity failure;

            write(
                output_line,
                string'("run_id,profile_id,scenario_id,transaction_index,request_sequence_id,accepted_cycle,accepted_sample,golden_result,response_produced,response_production_cycle,response_handshake,response_handshake_cycle,response_sequence_id,result_valid,result_data,result_quality,diagnostic_event,outlier_id_valid,outlier_id,transaction_close_cycle,pre_close_mode,post_close_mode,pre_close_active_mask,post_close_active_mask,pre_close_suspect_mask,post_close_suspect_mask,pre_close_isolated_mask,post_close_isolated_mask,pre_close_standby_ready,post_close_standby_ready,reset_aborted,reset_abort_cycle,transaction_terminal_status")
            );
            writeline(transactions_file, output_line);
            write(
                output_line,
                string'("run_id,profile_id,scenario_id,fault_event_id,transaction_index,request_sequence_id,replica_id,replica_present,commanded_fault_type,commanded_fault_enabled,commanded_data_xor_mask,commanded_sequence_xor_mask,commanded_delay_cycles,raw_record_valid,raw_sequence_id,raw_data,adapted_record_valid,adapted_sequence_id,adapted_data,record_sample_cycle,adapted_valid_assert_cycle")
            );
            writeline(replica_records_file, output_line);
            write(
                output_line,
                string'("run_id,observation_id,fault_event_id,event_index,cycle_index,simulation_time,edge_phase,transaction_index,event_type,replica_id,fault_type,reported_outlier_id,response_sequence_id,mode_before,mode_after,active_mask_before,active_mask_after,suspect_mask_before,suspect_mask_after,isolated_mask_before,isolated_mask_after,detail_code")
            );
            writeline(events_file, output_line);

            for transaction_index in 1 to transaction_count loop
                transaction_value := transactions(transaction_index);
                first_field := true;
                append_field(output_line, first_field, RUN_ID);
                append_field(output_line, first_field, PROFILE_ID);
                append_field(output_line, first_field, SCENARIO_ID);
                append_field(output_line, first_field,
                             decimal_text(transaction_value.transaction_index));
                append_field(output_line, first_field,
                             hex16_text(transaction_value.request_sequence_id));
                append_field(output_line, first_field,
                             decimal_text(transaction_value.accepted_cycle));
                append_field(output_line, first_field,
                             hex16_text(transaction_value.accepted_sample));
                append_field(output_line, first_field,
                             hex16_text(transaction_value.golden_result_value));
                append_field(output_line, first_field,
                             boolean_text(transaction_value.response_produced));
                if transaction_value.response_produced then
                    append_field(output_line, first_field,
                        decimal_text(transaction_value.response_production_cycle));
                else
                    append_field(output_line, first_field, "NA");
                end if;
                append_field(output_line, first_field,
                             boolean_text(transaction_value.response_handshake));
                if transaction_value.response_handshake then
                    append_field(output_line, first_field,
                        decimal_text(transaction_value.response_handshake_cycle));
                else
                    append_field(output_line, first_field, "NA");
                end if;
                if transaction_value.response_produced then
                    append_field(output_line, first_field,
                                 hex16_text(transaction_value.response_sequence_id));
                    append_field(output_line, first_field,
                                 bit_text(transaction_value.result_valid_value));
                    append_field(output_line, first_field,
                                 hex16_text(transaction_value.result_data_value));
                    append_field(output_line, first_field,
                                 quality_text(transaction_value.result_quality_value));
                    append_field(output_line, first_field,
                                 bit_text(transaction_value.diagnostic_event_value));
                    append_field(output_line, first_field,
                                 bit_text(transaction_value.outlier_id_valid_value));
                    if transaction_value.outlier_id_valid_value = '1' then
                        append_field(output_line, first_field,
                                     binary_text(transaction_value.outlier_id_value));
                    else
                        append_field(output_line, first_field, "NA");
                    end if;
                else
                    for missing_response_field in 1 to 7 loop
                        append_field(output_line, first_field, "NA");
                    end loop;
                end if;
                if transaction_value.close_observed then
                    append_field(output_line, first_field,
                                 decimal_text(transaction_value.close_cycle));
                    append_field(output_line, first_field,
                                 mode_text(transaction_value.pre_close_mode));
                    append_field(output_line, first_field,
                                 mode_text(transaction_value.post_close_mode));
                    append_field(output_line, first_field,
                                 binary_text(transaction_value.pre_close_active_mask));
                    append_field(output_line, first_field,
                                 binary_text(transaction_value.post_close_active_mask));
                    append_field(output_line, first_field,
                                 binary_text(transaction_value.pre_close_suspect_mask));
                    append_field(output_line, first_field,
                                 binary_text(transaction_value.post_close_suspect_mask));
                    append_field(output_line, first_field,
                                 binary_text(transaction_value.pre_close_isolated_mask));
                    append_field(output_line, first_field,
                                 binary_text(transaction_value.post_close_isolated_mask));
                else
                    for missing_close_field in 1 to 9 loop
                        append_field(output_line, first_field, "NA");
                    end loop;
                end if;
                append_field(output_line, first_field, "NA");
                append_field(output_line, first_field, "NA");
                append_field(output_line, first_field,
                             boolean_text(transaction_value.reset_aborted));
                if transaction_value.reset_aborted then
                    append_field(output_line, first_field,
                                 decimal_text(transaction_value.reset_abort_cycle));
                else
                    append_field(output_line, first_field, "NA");
                end if;
                append_field(output_line, first_field,
                             terminal_status_text(transaction_value.terminal_status));
                writeline(transactions_file, output_line);
            end loop;

            for replica_row in 1 to replica_record_count loop
                replica_value := replica_records(replica_row);
                first_field := true;
                append_field(output_line, first_field, RUN_ID);
                append_field(output_line, first_field, PROFILE_ID);
                append_field(output_line, first_field, SCENARIO_ID);
                if replica_value.fault_event_id = 0 then
                    append_field(output_line, first_field, "NA");
                else
                    append_field(output_line, first_field,
                        identifier_text("FE", replica_value.fault_event_id));
                end if;
                append_field(output_line, first_field,
                             decimal_text(replica_value.transaction_index));
                append_field(output_line, first_field,
                             hex16_text(replica_value.request_sequence_id));
                append_field(output_line, first_field,
                             lane_name(replica_value.replica_index));
                append_field(output_line, first_field, "1");
                append_field(output_line, first_field,
                    fault_command_text(replica_value.commanded_profile.fault_type));
                append_field(output_line, first_field,
                    bit_text(replica_value.commanded_profile.enabled));
                append_field(output_line, first_field,
                    hex16_text(replica_value.commanded_profile.data_xor_mask));
                append_field(output_line, first_field,
                    hex16_text(replica_value.commanded_profile.sequence_xor_mask));
                append_field(output_line, first_field,
                    decimal_text(replica_value.commanded_profile.delay_cycles));
                append_field(output_line, first_field,
                             bit_text(replica_value.raw_valid));
                append_field(output_line, first_field,
                             hex16_text(replica_value.raw_sequence_id));
                append_field(output_line, first_field,
                             hex16_text(replica_value.raw_data));
                append_field(output_line, first_field,
                             bit_text(replica_value.adapted_valid));
                append_field(output_line, first_field,
                             hex16_text(replica_value.adapted_sequence_id));
                append_field(output_line, first_field,
                             hex16_text(replica_value.adapted_data));
                append_field(output_line, first_field,
                             decimal_text(replica_value.record_sample_cycle));
                if replica_value.adapted_valid_asserted then
                    append_field(output_line, first_field,
                        decimal_text(replica_value.adapted_valid_assert_cycle));
                else
                    append_field(output_line, first_field, "NA");
                end if;
                writeline(replica_records_file, output_line);
            end loop;

            for output_event_index in 1 to event_count loop
                event_value := events(output_event_index);
                first_field := true;
                append_field(output_line, first_field, RUN_ID);
                append_field(output_line, first_field,
                             identifier_text("OB", event_value.observation_id));
                if event_value.fault_event_id = 0 then
                    append_field(output_line, first_field, "NA");
                else
                    append_field(output_line, first_field,
                        identifier_text("FE", event_value.fault_event_id));
                end if;
                append_field(output_line, first_field,
                             decimal_text(event_value.event_index));
                append_field(output_line, first_field,
                             decimal_text(event_value.cycle_index));
                append_field(output_line, first_field,
                             time'image(event_value.simulation_time));
                append_field(output_line, first_field,
                             edge_phase_text(event_value.edge_phase));
                if event_value.transaction_index = 0 then
                    append_field(output_line, first_field, "NA");
                else
                    append_field(output_line, first_field,
                        decimal_text(event_value.transaction_index));
                end if;
                append_field(output_line, first_field,
                             event_type_text(event_value.event_kind));
                append_field(output_line, first_field,
                             lane_name(event_value.replica_index));
                if event_value.fault_event_id = 0 then
                    append_field(output_line, first_field, "NA");
                else
                    append_field(output_line, first_field,
                             logical_fault_text(event_value.fault_profile));
                end if;
                if event_value.has_reported_outlier then
                    append_field(output_line, first_field,
                             binary_text(event_value.reported_outlier_id));
                else
                    append_field(output_line, first_field, "NA");
                end if;
                if event_value.has_response_sequence then
                    append_field(output_line, first_field,
                             hex16_text(event_value.response_sequence_id));
                else
                    append_field(output_line, first_field, "NA");
                end if;
                if event_value.has_state_snapshot then
                    append_field(output_line, first_field,
                             mode_text(event_value.mode_before));
                    append_field(output_line, first_field,
                             mode_text(event_value.mode_after));
                    append_field(output_line, first_field,
                             binary_text(event_value.active_mask_before));
                    append_field(output_line, first_field,
                             binary_text(event_value.active_mask_after));
                    append_field(output_line, first_field,
                             binary_text(event_value.suspect_mask_before));
                    append_field(output_line, first_field,
                             binary_text(event_value.suspect_mask_after));
                    append_field(output_line, first_field,
                             binary_text(event_value.isolated_mask_before));
                    append_field(output_line, first_field,
                             binary_text(event_value.isolated_mask_after));
                else
                    for unavailable_state_field in 1 to 8 loop
                        append_field(output_line, first_field, "NA");
                    end loop;
                end if;
                append_field(output_line, first_field,
                             detail_text(event_value.detail_code));
                writeline(events_file, output_line);
            end loop;

            file_close(transactions_file);
            file_close(replica_records_file);
            file_close(events_file);
        end procedure write_csv_outputs;

        variable no_associations : fault_id_array_t := (others => 0);
        variable no_profiles : fault_profile_array_t := NORMAL_PROFILES;
        variable sample_value : std_logic_vector(15 downto 0);
        variable expected_event_count : natural;
        variable expected_quality : result_quality_t;
        variable expected_diagnostic : std_logic;
        variable expected_outlier_valid : std_logic;
        variable expected_mode : system_mode_t;
        variable expected_post_active : std_logic_vector(3 downto 0);
        variable expected_post_isolated : std_logic_vector(3 downto 0);
    begin
        assert (SENSITIVITY_ONLY or M >= 2) and
               (SENSITIVITY_ONLY or 26 + (3 * M) <= MAX_TRANSACTIONS)
            report "B2 directed suite transaction capacity is insufficient"
            severity failure;
        assert SENSITIVITY_ONLY or
               (26 + (3 * M)) * LANE_COUNT <= MAX_REPLICA_RECORDS
            report "B2 directed suite replica-record capacity is insufficient"
            severity failure;

        assert OUTPUT_DIRECTORY'length = 0 or
               (RUN_ID'length > 0 and SCENARIO_ID'length > 0)
            report "B2 CSV output requires non-empty RUN_ID and SCENARIO_ID"
            severity failure;

        emit_unassociated_event(
            EVENT_RUN_START,
            0,
            0,
            now,
            EDGE_PRE_FIRST_RISING
        );
        advance_rising_edge;
        reset_b2_system;

        if SENSITIVITY_ONLY then
            for delay_index in 1 to 3 loop
                profile_set := NORMAL_PROFILES;
                profile_set(0) := delayed_profile(delay_index);
                derive_window_vote := true;
                submit_transaction(
                    std_logic_vector(to_unsigned(16#7600# + delay_index * 16, 16)),
                    profile_set,
                    '1',
                    golden_result(
                        std_logic_vector(to_unsigned(16#7600# + delay_index * 16, 16)),
                        CAL_OFFSET
                    ),
                    RESULT_QUALITY_NOMINAL,
                    '0',
                    '0',
                    "00"
                );
                derive_window_vote := false;
                assert transactions(transaction_count).close_cycle =
                           transactions(transaction_count).accepted_cycle + W and
                       replica_records(
                           replica_slot(transaction_count, 0)
                       ).commanded_profile.delay_cycles = delay_index
                    report "B2 sensitivity delay did not retain its absolute timing/profile"
                    severity failure;
                if transactions(transaction_count).outlier_id_valid_value = '1' then
                    if M = 1 then
                        sensitivity_window_isolations :=
                            sensitivity_window_isolations + 1;
                        assert transactions(transaction_count).post_close_mode =
                                   MODE_DEGRADED_DUPLEX and
                               transactions(transaction_count).post_close_active_mask =
                                   "0110" and
                               transactions(transaction_count).post_close_isolated_mask =
                                   "0001"
                            report "B2 M=1 sensitivity did not isolate on the observed unique outlier"
                            severity failure;
                    else
                        assert transactions(transaction_count).post_close_mode =
                                   MODE_TRIPLEX_SUSPECT and
                               transactions(transaction_count).post_close_active_mask =
                                   INITIAL_ACTIVE_MASK and
                               transactions(transaction_count).post_close_suspect_mask =
                                   "0001"
                            report "B2 delayed unique outlier caused an unexpected isolation"
                            severity failure;
                    end if;
                else
                    assert transactions(transaction_count).post_close_mode =
                               MODE_TRIPLEX_NOMINAL and
                           transactions(transaction_count).post_close_active_mask =
                               INITIAL_ACTIVE_MASK and
                           transactions(transaction_count).post_close_suspect_mask =
                               "0000"
                        report "B2 in-window delayed response caused an unexpected state transition"
                        severity failure;
                end if;
                for settle_cycle in 1 to 4 loop
                    exit when replica_records(
                        replica_slot(transaction_count, 0)
                    ).adapted_valid_asserted;
                    advance_rising_edge;
                    wait for 1 ns;
                    observe_adapted_valid;
                end loop;
                assert replica_records(
                           replica_slot(transaction_count, 0)
                       ).adapted_valid_asserted
                    report "B2 sensitivity delayed response was not observed"
                    severity failure;
                assert replica_records(
                           replica_slot(transaction_count, 0)
                       ).adapted_valid_assert_cycle =
                           transactions(transaction_count).accepted_cycle +
                           delay_index
                    report "B2 sensitivity adapted-valid cycle differs from its commanded delay"
                    severity failure;
                if system_mode = MODE_DEGRADED_DUPLEX then
                    expected_quality := RESULT_QUALITY_DEGRADED;
                else
                    expected_quality := RESULT_QUALITY_NOMINAL;
                end if;
                submit_transaction(
                    std_logic_vector(to_unsigned(16#7608# + delay_index * 16, 16)),
                    NORMAL_PROFILES,
                    '1',
                    golden_result(
                        std_logic_vector(to_unsigned(16#7608# + delay_index * 16, 16)),
                        CAL_OFFSET
                    ),
                    expected_quality,
                    '0',
                    '0',
                    "00"
                );
                reset_b2_system;
            end loop;

            for target in lane_index_t loop
                reset_b2_system;
                case target is
                    when 0 =>
                        current_outlier_id := "00";
                        expected_active_mask := "0110";
                        expected_isolated_mask := "0001";
                    when 1 =>
                        current_outlier_id := "01";
                        expected_active_mask := "0101";
                        expected_isolated_mask := "0010";
                    when 2 =>
                        current_outlier_id := "10";
                        expected_active_mask := "0011";
                        expected_isolated_mask := "0100";
                end case;
                profile_set := NORMAL_PROFILES;
                profile_set(target) := data_profile(x"0001");
                for mismatch_index in 1 to 4 loop
                    if mismatch_index < M then
                        expected_quality := RESULT_QUALITY_NOMINAL;
                        expected_suspect_mask := expected_isolated_mask;
                        expected_diagnostic := '1';
                        expected_outlier_valid := '1';
                        expected_mode := MODE_TRIPLEX_SUSPECT;
                        expected_post_active := INITIAL_ACTIVE_MASK;
                        expected_post_isolated := "0000";
                    elsif mismatch_index = M then
                        expected_quality := RESULT_QUALITY_DEGRADED;
                        expected_suspect_mask := "0000";
                        expected_diagnostic := '1';
                        expected_outlier_valid := '1';
                        expected_mode := MODE_DEGRADED_DUPLEX;
                        expected_post_active := expected_active_mask;
                        expected_post_isolated := expected_isolated_mask;
                    else
                        expected_quality := RESULT_QUALITY_DEGRADED;
                        expected_suspect_mask := "0000";
                        expected_diagnostic := '0';
                        expected_outlier_valid := '0';
                        expected_mode := MODE_DEGRADED_DUPLEX;
                        expected_post_active := expected_active_mask;
                        expected_post_isolated := expected_isolated_mask;
                    end if;
                    sample_value := std_logic_vector(
                        to_unsigned(16#7100# + target * 16 + mismatch_index, 16)
                    );
                    submit_transaction(
                        sample_value,
                        profile_set,
                        '1',
                        golden_result(sample_value, CAL_OFFSET),
                        expected_quality,
                        expected_diagnostic,
                        expected_outlier_valid,
                        current_outlier_id
                    );
                    assert transactions(transaction_count).post_close_mode =
                               expected_mode and
                           transactions(transaction_count).post_close_active_mask =
                               expected_post_active and
                           transactions(transaction_count).post_close_suspect_mask =
                               expected_suspect_mask and
                           transactions(transaction_count).post_close_isolated_mask =
                               expected_post_isolated
                        report "B2 sensitivity M threshold changed state at the wrong close"
                        severity failure;
                end loop;
                for suffix_index in 0 to 4 loop
                    if suffix_index = 0 then
                        profile_set := NORMAL_PROFILES;
                    end if;
                    sample_value := std_logic_vector(
                        to_unsigned(16#7110# + target * 16 + suffix_index, 16)
                    );
                    submit_transaction(
                        sample_value,
                        NORMAL_PROFILES,
                        '1',
                        golden_result(sample_value, CAL_OFFSET),
                        RESULT_QUALITY_DEGRADED,
                        '0',
                        '0',
                        "00"
                    );
                    assert transactions(transaction_count).post_close_mode =
                               MODE_DEGRADED_DUPLEX and
                           transactions(transaction_count).post_close_active_mask =
                               expected_active_mask and
                           transactions(transaction_count).post_close_isolated_mask =
                               expected_isolated_mask
                        report "B2 sensitivity healthy suffix left degraded mode"
                        severity failure;
                end loop;
            end loop;
        else
        submit_transaction(
            x"FFFF", NORMAL_PROFILES, '1',
            golden_result(x"FFFF", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL, '0', '0', "00"
        );
        assert transactions(transaction_count).post_close_mode =
                   MODE_TRIPLEX_NOMINAL and
               transactions(transaction_count).post_close_active_mask =
                   INITIAL_ACTIVE_MASK and
               transactions(transaction_count).post_close_isolated_mask =
                   "0000"
            report "B2 healthy initial triplex state is incorrect"
            severity failure;

        submit_reset_abort_case;
        submit_transaction(
            x"4A01", NORMAL_PROFILES, '1',
            golden_result(x"4A01", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL, '0', '0', "00"
        );
        assert transactions(transaction_count).post_close_mode =
                   MODE_TRIPLEX_NOMINAL and
               transactions(transaction_count).post_close_active_mask =
                   INITIAL_ACTIVE_MASK and
               transactions(transaction_count).post_close_isolated_mask =
                   "0000"
            report "B2 normal request did not complete after reset abort"
            severity failure;

        for target in lane_index_t loop
            profile_set := NORMAL_PROFILES;
            profile_set(target) := data_profile(x"0001");
            sample_value := std_logic_vector(
                to_unsigned(16#5100# + target * 16, 16)
            );
            case target is
                when 0 => current_outlier_id := "00";
                when 1 => current_outlier_id := "01";
                when 2 => current_outlier_id := "10";
            end case;
            submit_transaction(
                sample_value, profile_set, '1',
                golden_result(sample_value, CAL_OFFSET),
                RESULT_QUALITY_NOMINAL, '1', '1', current_outlier_id
            );
            assert transactions(transaction_count).post_close_mode =
                       MODE_TRIPLEX_SUSPECT and
                   transactions(transaction_count).post_close_active_mask =
                       INITIAL_ACTIVE_MASK and
                   transactions(transaction_count).post_close_isolated_mask =
                       "0000"
                report "B2 transient outlier did not enter suspect without isolation"
                severity failure;
            submit_transaction(
                std_logic_vector(to_unsigned(16#5200# + target, 16)),
                NORMAL_PROFILES,
                '1',
                golden_result(
                    std_logic_vector(to_unsigned(16#5200# + target, 16)),
                    CAL_OFFSET
                ),
                RESULT_QUALITY_NOMINAL,
                '0',
                '0',
                "00"
            );
            assert transactions(transaction_count).post_close_mode =
                       MODE_TRIPLEX_NOMINAL and
                   transactions(transaction_count).post_close_suspect_mask =
                       "0000"
                report "B2 transient restoration did not clear suspicion"
                severity failure;
        end loop;

        profile_set := NORMAL_PROFILES;
        profile_set(0) := data_profile(x"0001");
        submit_transaction(
            x"5301", profile_set, '1',
            golden_result(x"5301", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL, '1', '1', "00"
        );
        saved_fault_event_id :=
            replica_records(replica_slot(transaction_count, 0)).fault_event_id;
        submit_transaction(
            x"5302", NORMAL_PROFILES, '1',
            golden_result(x"5302", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL, '0', '0', "00"
        );
        assert transactions(transaction_count).post_close_mode =
                   MODE_TRIPLEX_NOMINAL and
               replica_records(replica_slot(transaction_count, 0)).
                   fault_event_id = 0
            report "B2 healthy transaction did not interrupt mismatch persistence"
            severity failure;
        submit_transaction(
            x"5303", profile_set, '1',
            golden_result(x"5303", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL, '1', '1', "00"
        );
        previous_fault_event_id :=
            replica_records(replica_slot(transaction_count, 0)).fault_event_id;
        assert previous_fault_event_id /= saved_fault_event_id
            report "B2 fault after healthy interruption reused its old event ID"
            severity failure;
        submit_transaction(
            x"5304", NORMAL_PROFILES, '1',
            golden_result(x"5304", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL, '0', '0', "00"
        );
        assert transactions(transaction_count).post_close_mode =
                   MODE_TRIPLEX_NOMINAL
            report "B2 interrupted persistence caused an unintended isolation"
            severity failure;

        run_isolation_case(0);
        expected_active_mask := "0110";
        expected_isolated_mask := "0001";
        expected_suspect_mask := "0000";
        profile_set := NORMAL_PROFILES;
        profile_set(1) := suppression_profile;
        submit_transaction(
            x"6801", profile_set, '0', (others => '0'),
            RESULT_QUALITY_INVALID, '1', '0', "00"
        );
        assert transactions(transaction_count).post_close_active_mask =
                   expected_active_mask and
               transactions(transaction_count).post_close_isolated_mask =
                   expected_isolated_mask
            report "B2 degraded suppression changed the active set"
            severity failure;
        submit_transaction(
            x"6802", NORMAL_PROFILES, '1',
            golden_result(x"6802", CAL_OFFSET),
            RESULT_QUALITY_DEGRADED, '0', '0', "00"
        );
        profile_set := NORMAL_PROFILES;
        profile_set(2) := stale_profile(x"0001");
        submit_transaction(
            x"6803", profile_set, '0', (others => '0'),
            RESULT_QUALITY_INVALID, '1', '0', "00"
        );
        assert transactions(transaction_count).post_close_active_mask =
                   expected_active_mask and
               transactions(transaction_count).post_close_isolated_mask =
                   expected_isolated_mask
            report "B2 degraded stale survivor changed the active set"
            severity failure;
        submit_transaction(
            x"6804", NORMAL_PROFILES, '1',
            golden_result(x"6804", CAL_OFFSET),
            RESULT_QUALITY_DEGRADED, '0', '0', "00"
        );

        reset_b2_system;
        run_isolation_case(1);
        reset_b2_system;
        run_isolation_case(2);

        reset_b2_system;

        profile_set := NORMAL_PROFILES;
        profile_set(0) := suppression_profile;
        submit_transaction(
            x"6901", profile_set, '1',
            golden_result(x"6901", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL, '1', '1', "00"
        );
        assert replica_records(replica_slot(transaction_count, 0)).adapted_valid =
                   '0' and
               replica_records(replica_slot(transaction_count, 1)).adapted_valid =
                   '1' and
               replica_records(replica_slot(transaction_count, 2)).adapted_valid =
                   '1' and
               replica_records(replica_slot(transaction_count, 1)).
                   adapted_sequence_id =
                   transactions(transaction_count).request_sequence_id and
               replica_records(replica_slot(transaction_count, 2)).
                   adapted_sequence_id =
                   transactions(transaction_count).request_sequence_id and
               replica_records(replica_slot(transaction_count, 1)).adapted_data =
                   transactions(transaction_count).golden_result_value and
               replica_records(replica_slot(transaction_count, 2)).adapted_data =
                   transactions(transaction_count).golden_result_value
            report "B2 initial-triplex omission did not leave a matching current B/C pair"
            severity failure;
        assert transactions(transaction_count).post_close_mode =
                   MODE_TRIPLEX_SUSPECT and
               transactions(transaction_count).post_close_active_mask =
                   INITIAL_ACTIVE_MASK and
               transactions(transaction_count).post_close_isolated_mask =
                   "0000"
            report "B2 initial-triplex omission did not diagnose A without isolation"
            severity failure;
        submit_transaction(
            x"6902", NORMAL_PROFILES, '1',
            golden_result(x"6902", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL, '0', '0', "00"
        );
        assert transactions(transaction_count).post_close_mode =
                   MODE_TRIPLEX_NOMINAL and
               transactions(transaction_count).post_close_suspect_mask =
                   "0000"
            report "B2 omission recovery did not restore nominal triplex"
            severity failure;

        profile_set := NORMAL_PROFILES;
        profile_set(2) := stale_profile(x"0001");
        submit_transaction(
            x"6903", profile_set, '1',
            golden_result(x"6903", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL, '1', '1', "10"
        );
        assert replica_records(replica_slot(transaction_count, 0)).adapted_valid =
                   '1' and
               replica_records(replica_slot(transaction_count, 1)).adapted_valid =
                   '1' and
               replica_records(replica_slot(transaction_count, 2)).adapted_valid =
                   '1' and
               replica_records(replica_slot(transaction_count, 0)).
                   adapted_sequence_id =
                   transactions(transaction_count).request_sequence_id and
               replica_records(replica_slot(transaction_count, 1)).
                   adapted_sequence_id =
                   transactions(transaction_count).request_sequence_id and
               replica_records(replica_slot(transaction_count, 2)).
                   adapted_sequence_id /=
                   transactions(transaction_count).request_sequence_id and
               replica_records(replica_slot(transaction_count, 0)).adapted_data =
                   transactions(transaction_count).golden_result_value and
               replica_records(replica_slot(transaction_count, 1)).adapted_data =
                   transactions(transaction_count).golden_result_value and
               replica_records(replica_slot(transaction_count, 2)).adapted_data =
                   transactions(transaction_count).golden_result_value
            report "B2 stale-sequence case did not retain two matching current records"
            severity failure;
        assert transactions(transaction_count).post_close_mode =
                   MODE_TRIPLEX_SUSPECT and
               transactions(transaction_count).post_close_active_mask =
                   INITIAL_ACTIVE_MASK and
               transactions(transaction_count).post_close_isolated_mask =
                   "0000"
            report "B2 initial-triplex stale sequence did not diagnose C without isolation"
            severity failure;
        submit_transaction(
            x"6904", NORMAL_PROFILES, '1',
            golden_result(x"6904", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL, '0', '0', "00"
        );
        assert transactions(transaction_count).post_close_mode =
                   MODE_TRIPLEX_NOMINAL and
               transactions(transaction_count).post_close_suspect_mask =
                   "0000"
            report "B2 stale-sequence recovery did not restore nominal triplex"
            severity failure;

        profile_set := NORMAL_PROFILES;
        profile_set(0) := data_profile(x"0001");
        profile_set(1) := data_profile(x"0002");
        profile_set(2) := data_profile(x"0004");
        submit_transaction(
            x"6905", profile_set, '0', (others => '0'),
            RESULT_QUALITY_INVALID, '1', '0', "00"
        );
        assert replica_records(replica_slot(transaction_count, 0)).adapted_valid =
                   '1' and
               replica_records(replica_slot(transaction_count, 1)).adapted_valid =
                   '1' and
               replica_records(replica_slot(transaction_count, 2)).adapted_valid =
                   '1' and
               replica_records(replica_slot(transaction_count, 0)).
                   adapted_sequence_id =
                   transactions(transaction_count).request_sequence_id and
               replica_records(replica_slot(transaction_count, 1)).
                   adapted_sequence_id =
                   transactions(transaction_count).request_sequence_id and
               replica_records(replica_slot(transaction_count, 2)).
                   adapted_sequence_id =
                   transactions(transaction_count).request_sequence_id and
               replica_records(replica_slot(transaction_count, 0)).adapted_data /=
                   replica_records(replica_slot(transaction_count, 1)).adapted_data and
               replica_records(replica_slot(transaction_count, 0)).adapted_data /=
                   replica_records(replica_slot(transaction_count, 2)).adapted_data and
               replica_records(replica_slot(transaction_count, 1)).adapted_data /=
                   replica_records(replica_slot(transaction_count, 2)).adapted_data
            report "B2 all-different records were not valid/current and pairwise distinct"
            severity failure;
        assert transactions(transaction_count).post_close_mode =
                   MODE_TRIPLEX_NOMINAL and
               transactions(transaction_count).post_close_active_mask =
                   INITIAL_ACTIVE_MASK and
               transactions(transaction_count).post_close_suspect_mask =
                   "0000" and
               transactions(transaction_count).post_close_isolated_mask =
                   "0000"
            report "B2 all-different records changed triplex state or isolated a lane"
            severity failure;
        submit_transaction(
            x"6906", NORMAL_PROFILES, '1',
            golden_result(x"6906", CAL_OFFSET),
            RESULT_QUALITY_NOMINAL, '0', '0', "00"
        );
        assert transactions(transaction_count).post_close_mode =
                   MODE_TRIPLEX_NOMINAL and
               transactions(transaction_count).post_close_active_mask =
                   INITIAL_ACTIVE_MASK and
               transactions(transaction_count).post_close_isolated_mask =
                   "0000"
            report "B2 all-different cleanup did not preserve nominal triplex"
            severity failure;
        end if;

        assert ((SENSITIVITY_ONLY and transaction_count = 33) or
                (not SENSITIVITY_ONLY and transaction_count = 26 + (3 * M))) and
               replica_record_count = transaction_count * LANE_COUNT
            report "B2 directed suite ended with unexpected record counts"
            severity failure;
        assert ((SENSITIVITY_ONLY and activation_count = restoration_count and
                 episode_count = 6) or
                (not SENSITIVITY_ONLY and activation_count = restoration_count + 1 and
                 episode_count = 16))
            report "B2 fault episodes were not restored or terminated exactly once"
            severity failure;
        assert isolation_event_count =
                   3 + sensitivity_window_isolations
            report "B2 did not isolate exactly one replica in each target case"
            severity failure;
        for lane in lane_index_t loop
            assert not active_fault(lane)
                report "B2 run ended with an unrestored adapter profile"
                severity failure;
        end loop;

        for transaction_index in 1 to transaction_count loop
            assert transactions(transaction_index).transaction_index =
                       transaction_index and
                   (transactions(transaction_index).reset_aborted or
                    (transactions(transaction_index).close_observed and
                     transactions(transaction_index).close_cycle =
                         transactions(transaction_index).accepted_cycle + W and
                     transactions(transaction_index).response_produced and
                     transactions(transaction_index).response_handshake and
                     transactions(transaction_index).terminal_status =
                         TX_RESPONSE_HANDSHAKEN))
                report "B2 transaction ledger is incomplete or non-monotonic"
                severity failure;
            if transactions(transaction_index).reset_aborted then
                assert not transactions(transaction_index).close_observed and
                       not transactions(transaction_index).response_produced and
                       not transactions(transaction_index).response_handshake and
                       transactions(transaction_index).reset_abort_cycle >
                           transactions(transaction_index).accepted_cycle and
                       transactions(transaction_index).terminal_status =
                           TX_RESET_ABORTED_BEFORE_PRODUCTION
                    report "B2 reset-aborted transaction evidence is incomplete"
                    severity failure;
            end if;
            for lane in lane_index_t loop
                assert replica_records(
                           replica_slot(transaction_index, lane)
                       ).transaction_index = transaction_index and
                       replica_records(
                           replica_slot(transaction_index, lane)
                       ).replica_index = lane
                    report "B2 replica rows are not exactly A/B/C"
                    severity failure;
            end loop;
        end loop;
        for event_index in 1 to event_count loop
            assert events(event_index).event_index = event_index and
                   events(event_index).observation_id > 0
                report "B2 event index/observation ID is invalid"
                severity failure;
            if events(event_index).event_kind = EVENT_REQUEST_ACCEPT then
                request_accept_event_count := request_accept_event_count + 1;
                assert events(event_index).fault_event_id = 0 and
                       events(event_index).transaction_index > 0
                    report "B2 REQUEST_ACCEPT must remain unassociated"
                    severity failure;
            end if;
            if events(event_index).event_kind = EVENT_FAULT_RESET_TERMINATION then
                reset_termination_count := reset_termination_count + 1;
                assert events(event_index).replica_index = 0 and
                       events(event_index).fault_event_id > 0
                    report "B2 reset fault termination lacks lane/episode association"
                    severity failure;
            end if;
            if events(event_index).event_kind = EVENT_RESET_ASSERTED then
                if events(event_index).transaction_index > 0 then
                    reset_assertion_event_count :=
                        reset_assertion_event_count + 1;
                    assert events(event_index).transaction_index =
                               reset_abort_transaction_index and
                           events(event_index).replica_index = 0 and
                           events(event_index).fault_event_id > 0
                        report "B2 reset assertion lacks outstanding transaction association"
                        severity failure;
                else
                    assert events(event_index).transaction_index = 0
                        report "B2 idle reset assertion has unexpected association"
                        severity failure;
                end if;
            end if;
            if events(event_index).event_kind = EVENT_RESET_ABORT then
                reset_abort_event_count := reset_abort_event_count + 1;
                assert events(event_index).transaction_index > 0 and
                       events(event_index).fault_event_id > 0 and
                       events(event_index).detail_code =
                           DETAIL_RESET_BEFORE_PRODUCTION
                    report "B2 reset abort lacks transaction/episode association"
                    severity failure;
            end if;
        end loop;
        assert request_accept_event_count = transaction_count
            report "B2 accepted-request and REQUEST_ACCEPT event counts differ"
            severity failure;
        assert (SENSITIVITY_ONLY and reset_abort_event_count = 0 and
                reset_termination_count = 0 and reset_assertion_event_count = 0) or
               (not SENSITIVITY_ONLY and reset_abort_event_count = 1 and
                reset_termination_count = 1 and reset_assertion_event_count = 1)
            report "B2 reset-abort lifecycle evidence is incomplete"
            severity failure;

        for event_index in 1 to event_count loop
            if events(event_index).event_kind = EVENT_RUN_END then
                assert false report "RUN_END emitted before finalization"
                    severity failure;
            end if;
        end loop;
        emit_unassociated_event(
            EVENT_RUN_END,
            cycle_count,
            0,
            now,
            EDGE_BETWEEN_EDGES
        );

        if OUTPUT_DIRECTORY'length > 0 then
            write_csv_outputs;
        end if;
        report "B2 DIAGNOSIS, ISOLATION, INITIAL-TRIPLEX OMISSION, STALE-SEQUENCE, AND ALL-DIFFERENT TESTS PASSED"
            severity note;
        simulation_done <= '1';
        wait;
    end process stimulus;
end architecture test;
