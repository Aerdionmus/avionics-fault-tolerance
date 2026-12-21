library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.avft_types_pkg.all;

entity tb_b1_static_tmr is
    generic (
        CAL_OFFSET      : natural range 0 to 65535 := 16;
        W               : positive range 1 to 255 := 2;
        SENSITIVITY_ONLY : boolean := false;
        OUTPUT_DIRECTORY : string := "";
        RUN_ID           : string := "";
        SCENARIO_ID      : string := "B1_DIRECTED_STATIC_TMR_SUITE"
    );
end entity tb_b1_static_tmr;

architecture test of tb_b1_static_tmr is
    constant PROFILE_ID           : string := "B1";
    constant MAX_TRANSACTIONS     : positive := 64;
    constant MAX_REPLICA_RECORDS  : positive := MAX_TRANSACTIONS * 3;
    constant MAX_EVENTS           : positive := 2048;
    constant REPLICA_COUNT        : positive := 3;
    constant DATA_FAULT_TYPE      : std_logic_vector(1 downto 0) := "01";
    constant SUPPRESS_FAULT_TYPE  : std_logic_vector(1 downto 0) := "10";
    constant STALE_FAULT_TYPE     : std_logic_vector(1 downto 0) := "11";

    subtype replica_index_t is natural range 0 to 2;
    subtype optional_replica_index_t is integer range -1 to 2;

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

    type fault_profile_array_t is array (replica_index_t) of fault_profile_t;
    type fault_id_array_t is array (replica_index_t) of natural;
    type boolean_array_t is array (replica_index_t) of boolean;
    type std_logic_array_t is array (replica_index_t) of std_logic;
    type slv2_array_t is array (replica_index_t) of std_logic_vector(1 downto 0);
    type slv16_array_t is array (replica_index_t) of std_logic_vector(15 downto 0);
    type natural_array_t is array (replica_index_t) of natural range 0 to 255;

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
        response_produced          : boolean;
        response_production_cycle  : natural;
        response_handshake         : boolean;
        response_handshake_cycle   : natural;
        response_sequence_id       : std_logic_vector(15 downto 0);
        result_valid_value         : std_logic;
        result_data_value          : std_logic_vector(15 downto 0);
        result_quality_value       : result_quality_t;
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
        response_produced         => false,
        response_production_cycle => 0,
        response_handshake        => false,
        response_handshake_cycle  => 0,
        response_sequence_id      => (others => '0'),
        result_valid_value        => '0',
        result_data_value         => (others => '0'),
        result_quality_value      => RESULT_QUALITY_NOMINAL,
        reset_aborted             => false,
        reset_abort_cycle         => 0,
        terminal_status           => TX_OPEN
    );

    type transaction_buffer_t is array (1 to MAX_TRANSACTIONS) of
        transaction_record_t;

    type replica_record_t is record
        transaction_index          : natural;
        request_sequence_id        : std_logic_vector(15 downto 0);
        replica_index              : replica_index_t;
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
        EVENT_RESPONSE_PRODUCTION,
        EVENT_RESPONSE_HANDSHAKE,
        EVENT_ADAPTED_VALID_ASSERT,
        EVENT_RESET_ASSERTED,
        EVENT_RESET_DEASSERTED,
        EVENT_RUN_END
    );

    type edge_phase_t is (
        EDGE_PRE_FIRST_RISING,
        EDGE_PRE_RISING,
        EDGE_POST_RISING_SETTLED,
        EDGE_FALLING,
        EDGE_BETWEEN_EDGES
    );

    type event_record_t is record
        event_index          : natural;
        observation_id       : natural;
        fault_event_id       : natural;
        cycle_index          : natural;
        transaction_index    : natural;
        simulation_time      : time;
        edge_phase           : edge_phase_t;
        event_kind           : event_kind_t;
        replica_index        : optional_replica_index_t;
        fault_profile        : fault_profile_t;
        response_sequence_id : std_logic_vector(15 downto 0);
    end record event_record_t;

    constant EMPTY_EVENT : event_record_t := (
        event_index          => 0,
        observation_id       => 0,
        fault_event_id       => 0,
        cycle_index          => 0,
        transaction_index    => 0,
        simulation_time      => 0 ns,
        edge_phase           => EDGE_BETWEEN_EDGES,
        event_kind           => EVENT_RUN_START,
        replica_index        => -1,
        fault_profile        => NORMAL_PROFILE,
        response_sequence_id => (others => '0')
    );

    type event_buffer_t is array (1 to MAX_EVENTS) of event_record_t;

    type response_state_t is (RESPONSE_EMPTY, RESPONSE_HELD);

    signal clk                  : std_logic := '0';
    signal rst_n                : std_logic := '1';
    signal sample_valid         : std_logic := '0';
    signal sample_ready         : std_logic;
    signal sample_data          : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal sample_sequence_id   : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal request_accept       : std_logic;
    signal captured_sample_data : std_logic_vector(15 downto 0);
    signal captured_sequence_id : std_logic_vector(15 downto 0);
    signal transaction_pending  : std_logic;
    signal collection_active    : std_logic;
    signal transaction_close    : std_logic;

    signal raw_valid            : std_logic_array_t := (others => '0');
    signal raw_sequence_id      : slv16_array_t := (others => (others => '0'));
    signal raw_data             : slv16_array_t := (others => (others => '0'));
    signal fault_enable         : std_logic_array_t := (others => '0');
    signal fault_type           : slv2_array_t := (others => (others => '0'));
    signal data_xor_mask        : slv16_array_t := (others => (others => '0'));
    signal sequence_xor_mask    : slv16_array_t := (others => (others => '0'));
    signal delay_cycles         : natural_array_t := (others => 0);
    signal adapted_valid        : std_logic_array_t := (others => '0');
    signal adapted_sequence_id  : slv16_array_t := (others => (others => '0'));
    signal adapted_data         : slv16_array_t := (others => (others => '0'));

    signal consensus_valid      : std_logic;
    signal consensus_sequence_id : std_logic_vector(15 downto 0);
    signal consensus_data       : std_logic_vector(15 downto 0);
    signal consensus_mask       : std_logic_vector(2 downto 0);

    signal response_ready       : std_logic := '0';
    signal response_valid       : std_logic := '0';
    signal response_sequence_id : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal result_valid         : std_logic := '0';
    signal result_data          : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal result_quality       : result_quality_t := RESULT_QUALITY_NOMINAL;
    signal response_state       : response_state_t := RESPONSE_EMPTY;
    signal simulation_done      : std_logic := '0';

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
        replica_index : replica_index_t
    ) return positive is
    begin
        return ((transaction_index - 1) * REPLICA_COUNT) +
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
        variable swap_character : character;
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
                assert false report "Non-binary value in B1 CSV record"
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
                    assert false report "Non-binary vector in B1 CSV record"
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
                assert false report "Non-binary hexadecimal B1 CSV value"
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

    function command_fault_type_text(
        value : std_logic_vector(1 downto 0)
    ) return string is
    begin
        case value is
            when "00" => return "NONE";
            when "01" => return "DATA_CORRUPTION";
            when "10" => return "VALID_SUPPRESSION";
            when "11" => return "STALE_SEQUENCE";
            when others =>
                assert false report "Unknown B1 adapter fault type"
                    severity failure;
                return "NA";
        end case;
    end function command_fault_type_text;

    function logical_fault_type_text(value : fault_profile_t) return string is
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
                assert false report "Unknown B1 logical fault type"
                    severity failure;
                return "NA";
        end case;
    end function logical_fault_type_text;

    function replica_name(index_value : optional_replica_index_t)
        return string is
    begin
        case index_value is
            when 0 => return "A";
            when 1 => return "B";
            when 2 => return "C";
            when others => return "NA";
        end case;
    end function replica_name;

    function event_type_text(value : event_kind_t) return string is
    begin
        case value is
            when EVENT_RUN_START => return "RUN_START";
            when EVENT_REQUEST_ACCEPT => return "REQUEST_ACCEPT";
            when EVENT_FAULT_ACTIVATION => return "FAULT_ACTIVATION";
            when EVENT_FAULT_RESTORATION => return "FAULT_RESTORATION";
            when EVENT_RESPONSE_PRODUCTION => return "RESPONSE_PRODUCTION";
            when EVENT_RESPONSE_HANDSHAKE => return "RESPONSE_HANDSHAKE";
            when EVENT_ADAPTED_VALID_ASSERT => return "ADAPTED_VALID_ASSERT";
            when EVENT_RESET_ASSERTED => return "RESET_ASSERTED";
            when EVENT_RESET_DEASSERTED => return "RESET_DEASSERTED";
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
                assert false report "Open B1 transaction cannot be written"
                    severity failure;
                return "NA";
        end case;
    end function terminal_status_text;

    function quality_text(value : result_quality_t) return string is
    begin
        case value is
            when RESULT_QUALITY_NOMINAL => return "NOMINAL";
            when RESULT_QUALITY_DEGRADED => return "DEGRADED";
            when RESULT_QUALITY_INVALID => return "INVALID";
            when RESULT_QUALITY_RESERVED => return "RESERVED";
            when others =>
                assert false report "Unknown B1 result quality"
                    severity failure;
                return "NA";
        end case;
    end function quality_text;

begin
    request_accept <= sample_valid and sample_ready and rst_n;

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

    replica_lanes : for lane in replica_index_t generate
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

    u_consensus_unit : entity work.consensus_unit
        port map (
            expected_sequence_id  => captured_sequence_id,
            replica_a_valid       => adapted_valid(0),
            replica_a_sequence_id => adapted_sequence_id(0),
            replica_a_data        => adapted_data(0),
            replica_b_valid       => adapted_valid(1),
            replica_b_sequence_id => adapted_sequence_id(1),
            replica_b_data        => adapted_data(1),
            replica_c_valid       => adapted_valid(2),
            replica_c_sequence_id => adapted_sequence_id(2),
            replica_c_data        => adapted_data(2),
            consensus_valid       => consensus_valid,
            consensus_sequence_id => consensus_sequence_id,
            consensus_data        => consensus_data,
            consensus_mask        => consensus_mask,
            outlier_id_valid      => open,
            outlier_id            => open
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

    b1_response_path : process (clk)
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                response_state       <= RESPONSE_EMPTY;
                response_valid       <= '0';
                response_sequence_id <= (others => '0');
                result_valid         <= '0';
                result_data          <= (others => '0');
                result_quality       <= RESULT_QUALITY_NOMINAL;
            else
                case response_state is
                    when RESPONSE_EMPTY =>
                        if transaction_close = '1' then
                            response_state <= RESPONSE_HELD;
                            response_valid <= '1';
                            response_sequence_id <= captured_sequence_id;
                            if consensus_valid = '1' and
                               consensus_sequence_id = captured_sequence_id then
                                result_valid <= '1';
                                result_data <= consensus_data;
                                result_quality <= RESULT_QUALITY_NOMINAL;
                            else
                                result_valid <= '0';
                                result_data <= (others => '0');
                                result_quality <= RESULT_QUALITY_INVALID;
                            end if;
                        end if;

                    when RESPONSE_HELD =>
                        if response_ready = '1' then
                            response_valid <= '0';
                            response_state <= RESPONSE_EMPTY;
                        end if;
                end case;
            end if;
        end if;
    end process b1_response_path;

    stimulus : process
        variable cycle_count                 : natural := 0;
        variable first_rising_seen           : boolean := false;
        variable transaction_count           : natural := 0;
        variable replica_record_count        : natural := 0;
        variable event_count                 : natural := 0;
        variable event_index_count           : natural := 0;
        variable observation_count           : natural := 0;
        variable next_fault_event_id         : natural := 0;
        variable activation_count            : natural := 0;
        variable restoration_count           : natural := 0;
        variable request_accept_event_count  : natural := 0;
        variable transactions                : transaction_buffer_t;
        variable replica_records             : replica_record_buffer_t;
        variable events                      : event_buffer_t;
        variable active_fault               : boolean_array_t :=
            (others => false);
        variable active_fault_ids            : fault_id_array_t := (others => 0);
        variable active_fault_profiles       : fault_profile_array_t :=
            NORMAL_PROFILES;
        variable transaction_fault_ids       : fault_id_array_t := (others => 0);
        variable transaction_fault_profiles  : fault_profile_array_t :=
            NORMAL_PROFILES;
        variable accepted_profiles           : fault_profile_array_t;
        variable transaction_value           : transaction_record_t;
        variable replica_value               : replica_record_t;
        variable event_value                 : event_record_t;
        variable profile_set                 : fault_profile_array_t :=
            NORMAL_PROFILES;
        variable sequence_value              : std_logic_vector(15 downto 0);
        variable golden_value                : std_logic_vector(15 downto 0);
        variable expected_lane_valid         : std_logic;
        variable expected_lane_sequence      : std_logic_vector(15 downto 0);
        variable expected_lane_data          : std_logic_vector(15 downto 0);
        variable transaction_fault_id_copy   : fault_id_array_t;
        variable transaction_fault_profile_copy : fault_profile_array_t;
        variable saved_fault_event_id        : natural;
        variable first_persistent_transaction : natural;
        variable episode_count               : natural := 0;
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

        procedure append_event_row(
            constant observation_id_value : in natural;
            constant event_kind_value : in event_kind_t;
            constant event_cycle : in natural;
            constant event_transaction : in natural;
            constant event_time : in time;
            constant event_phase : in edge_phase_t;
            constant fault_id : in natural;
            constant replica_index_value : in optional_replica_index_t;
            constant profile_value : in fault_profile_t;
            constant response_sequence : in std_logic_vector(15 downto 0)
        ) is
        begin
            assert event_count < MAX_EVENTS
                report "B1 event buffer capacity exceeded"
                severity failure;
            event_count := event_count + 1;
            event_index_count := event_index_count + 1;
            event_value := EMPTY_EVENT;
            event_value.event_index := event_index_count;
            event_value.observation_id := observation_id_value;
            event_value.fault_event_id := fault_id;
            event_value.cycle_index := event_cycle;
            event_value.transaction_index := event_transaction;
            event_value.simulation_time := event_time;
            event_value.edge_phase := event_phase;
            event_value.event_kind := event_kind_value;
            event_value.replica_index := replica_index_value;
            event_value.fault_profile := profile_value;
            event_value.response_sequence_id := response_sequence;
            events(event_count) := event_value;
        end procedure append_event_row;

        procedure emit_event(
            constant event_kind_value : in event_kind_t;
            constant event_cycle : in natural;
            constant event_transaction : in natural;
            constant event_time : in time;
            constant event_phase : in edge_phase_t;
            constant fault_id : in natural;
            constant replica_index_value : in optional_replica_index_t;
            constant profile_value : in fault_profile_t;
            constant response_sequence : in std_logic_vector(15 downto 0)
        ) is
        begin
            observation_count := observation_count + 1;
            append_event_row(
                observation_count,
                event_kind_value,
                event_cycle,
                event_transaction,
                event_time,
                event_phase,
                fault_id,
                replica_index_value,
                profile_value,
                response_sequence
            );
        end procedure emit_event;

        procedure emit_unassociated_event(
            constant event_kind_value : in event_kind_t;
            constant event_cycle : in natural;
            constant event_transaction : in natural;
            constant event_time : in time;
            constant event_phase : in edge_phase_t
        ) is
        begin
            emit_event(
                event_kind_value,
                event_cycle,
                event_transaction,
                event_time,
                event_phase,
                0,
                -1,
                NORMAL_PROFILE,
                (others => '0')
            );
        end procedure emit_unassociated_event;

        procedure emit_associated_observation(
            constant event_kind_value : in event_kind_t;
            constant event_cycle : in natural;
            constant event_transaction : in natural;
            constant event_time : in time;
            constant event_phase : in edge_phase_t;
            constant association_ids : in fault_id_array_t;
            constant association_profiles : in fault_profile_array_t;
            constant response_sequence : in std_logic_vector(15 downto 0)
        ) is
            variable has_association : boolean := false;
            variable observation_id_value : natural;
        begin
            observation_count := observation_count + 1;
            observation_id_value := observation_count;
            for lane in replica_index_t loop
                if association_ids(lane) /= 0 then
                    has_association := true;
                    append_event_row(
                        observation_id_value,
                        event_kind_value,
                        event_cycle,
                        event_transaction,
                        event_time,
                        event_phase,
                        association_ids(lane),
                        lane,
                        association_profiles(lane),
                        response_sequence
                    );
                end if;
            end loop;
            if not has_association then
                append_event_row(
                    observation_id_value,
                    event_kind_value,
                    event_cycle,
                    event_transaction,
                    event_time,
                    event_phase,
                    0,
                    -1,
                    NORMAL_PROFILE,
                    response_sequence
                );
            end if;
        end procedure emit_associated_observation;

        procedure observe_adapted_valid is
        begin
            for lane in replica_index_t loop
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
                        (others => '0')
                    );
                end if;
            end loop;
        end procedure observe_adapted_valid;

        procedure submit_transaction(
            constant sample_value : in std_logic_vector(15 downto 0);
            constant requested_profiles : in fault_profile_array_t;
            constant expected_valid : in std_logic;
            constant expected_data : in std_logic_vector(15 downto 0)
        ) is
            variable accepted_sample : std_logic_vector(15 downto 0);
            variable accepted_sequence : std_logic_vector(15 downto 0);
            variable captured_profile : fault_profile_t;
            variable lane_fault_id : natural;
            variable accepted_golden : std_logic_vector(15 downto 0);
            variable response_data_expected : std_logic_vector(15 downto 0);
        begin
            wait until falling_edge(clk);
            assert sample_ready = '1' and response_valid = '0' and
                   response_ready = '0'
                report "B1 request offered before the previous handshake completed"
                severity failure;

            for lane in replica_index_t loop
                fault_enable(lane) <= requested_profiles(lane).enabled;
                fault_type(lane) <= requested_profiles(lane).fault_type;
                data_xor_mask(lane) <= requested_profiles(lane).data_xor_mask;
                sequence_xor_mask(lane) <=
                    requested_profiles(lane).sequence_xor_mask;
                delay_cycles(lane) <= requested_profiles(lane).delay_cycles;
            end loop;
            sample_data <= sample_value;
            sample_sequence_id <= std_logic_vector(
                to_unsigned(16#A000# + transaction_count + 1, 16)
            );
            sample_valid <= '1';
            wait for 1 ns;

            assert request_accept = '1' and sample_ready = '1' and
                   sample_data = sample_value
                report "B1 request/profile controls were not ready for acceptance"
                severity failure;
            for lane in replica_index_t loop
                assert fault_enable(lane) = requested_profiles(lane).enabled and
                       fault_type(lane) = requested_profiles(lane).fault_type and
                       data_xor_mask(lane) =
                           requested_profiles(lane).data_xor_mask and
                       sequence_xor_mask(lane) =
                           requested_profiles(lane).sequence_xor_mask and
                       delay_cycles(lane) =
                           requested_profiles(lane).delay_cycles
                    report "B1 adapter profile was not configured before acceptance"
                    severity failure;
            end loop;

            advance_rising_edge;
            assert rst_n = '1' and request_accept = '1' and
                   sample_valid = '1' and sample_ready = '1'
                report "B1 request was not accepted at its rising edge"
                severity failure;
            accepted_sample := sample_data;
            accepted_sequence := sample_sequence_id;
            accepted_golden := golden_result(accepted_sample, CAL_OFFSET);
            assert transaction_count < MAX_TRANSACTIONS
                report "B1 transaction buffer capacity exceeded"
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
            for lane in replica_index_t loop
                captured_profile.enabled := fault_enable(lane);
                captured_profile.fault_type := fault_type(lane);
                captured_profile.data_xor_mask := data_xor_mask(lane);
                captured_profile.sequence_xor_mask :=
                    sequence_xor_mask(lane);
                captured_profile.delay_cycles := delay_cycles(lane);
                accepted_profiles(lane) := captured_profile;
                assert same_profile(captured_profile, requested_profiles(lane))
                    report "B1 captured profile differs from its accepted command"
                    severity failure;

                lane_fault_id := 0;
                if active_fault(lane) then
                    if is_normal_profile(captured_profile) then
                        emit_event(
                            EVENT_FAULT_RESTORATION,
                            cycle_count,
                            transaction_count,
                            now,
                            EDGE_PRE_RISING,
                            active_fault_ids(lane),
                            lane,
                            active_fault_profiles(lane),
                            (others => '0')
                        );
                        restoration_count := restoration_count + 1;
                        active_fault(lane) := false;
                        active_fault_ids(lane) := 0;
                        active_fault_profiles(lane) := NORMAL_PROFILE;
                    else
                        assert same_profile(
                                   captured_profile,
                                   active_fault_profiles(lane)
                               )
                            report "B1 fault profile changed without normal restoration"
                            severity failure;
                        lane_fault_id := active_fault_ids(lane);
                    end if;
                elsif not is_normal_profile(captured_profile) then
                    assert next_fault_event_id < MAX_EVENTS
                        report "B1 fault-event ID capacity exceeded"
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
                        (others => '0')
                    );
                    activation_count := activation_count + 1;
                    episode_count := episode_count + 1;
                end if;

                transaction_fault_ids(lane) := lane_fault_id;
                if lane_fault_id /= 0 then
                    transaction_fault_profiles(lane) := captured_profile;
                end if;
            end loop;

            assert replica_record_count + REPLICA_COUNT <=
                       MAX_REPLICA_RECORDS
                report "B1 replica-record buffer capacity exceeded"
                severity failure;
            sample_valid <= '0';
            wait for 1 ns;
            assert captured_sample_data = accepted_sample and
                   captured_sequence_id = accepted_sequence
                report "B1 accepted request did not settle into the transaction controller"
                severity failure;

            for lane in replica_index_t loop
                assert raw_valid(lane) = '1' and
                       raw_sequence_id(lane) = accepted_sequence and
                       raw_data(lane) = accepted_golden
                    report "B1 raw processing-replica sample is incorrect"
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
                    report "B1 initial adapted record differs from its captured profile"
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
            assert replica_record_count = transaction_count * REPLICA_COUNT
                report "B1 must create exactly three replica rows per accepted request"
                severity failure;

            observe_adapted_valid;
            loop
                advance_rising_edge;
                if transaction_close = '1' then
                    assert not transactions(transaction_count).close_observed
                        report "B1 observed duplicate transaction close"
                        severity failure;
                    transactions(transaction_count).close_observed := true;
                    transactions(transaction_count).close_cycle := cycle_count;
                end if;
                wait for 1 ns;
                observe_adapted_valid;
                exit when response_valid = '1';
            end loop;

            assert transactions(transaction_count).close_observed and
                   cycle_count = transactions(transaction_count).accepted_cycle + W and
                   cycle_count = transactions(transaction_count).close_cycle
                report "B1 response did not close at the configured W boundary"
                severity failure;
            assert not transactions(transaction_count).response_produced
                report "B1 observed duplicate response production"
                severity failure;
            assert response_sequence_id = accepted_sequence and
                   result_valid = expected_valid
                report "B1 response validity/sequence differs from its expected outcome"
                severity failure;
            if expected_valid = '1' then
                assert expected_data = accepted_golden and
                       result_data = expected_data and
                       result_quality = RESULT_QUALITY_NOMINAL
                    report "B1 matching-pair result is not the golden result"
                    severity failure;
            else
                assert result_data = x"0000" and
                       result_quality = RESULT_QUALITY_INVALID
                    report "B1 invalid consensus response has incorrect fields"
                    severity failure;
            end if;

            transactions(transaction_count).response_produced := true;
            transactions(transaction_count).response_production_cycle :=
                cycle_count;
            transactions(transaction_count).response_sequence_id :=
                response_sequence_id;
            transactions(transaction_count).result_valid_value := result_valid;
            transactions(transaction_count).result_data_value := result_data;
            transactions(transaction_count).result_quality_value :=
                result_quality;
            transaction_fault_id_copy := transaction_fault_ids;
            transaction_fault_profile_copy := transaction_fault_profiles;
            emit_associated_observation(
                EVENT_RESPONSE_PRODUCTION,
                cycle_count,
                transaction_count,
                now,
                EDGE_POST_RISING_SETTLED,
                transaction_fault_id_copy,
                transaction_fault_profile_copy,
                response_sequence_id
            );

            wait until falling_edge(clk);
            assert response_valid = '1'
                report "B1 response_valid was not held while awaiting handshake"
                severity failure;
            response_ready <= '1';
            advance_rising_edge;
            assert rst_n = '1' and response_valid = '1' and
                   response_ready = '1'
                report "B1 response handshake conditions were not met"
                severity failure;
            assert transactions(transaction_count).response_produced and
                   not transactions(transaction_count).response_handshake
                report "B1 handshake preceded production or was duplicated"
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
                transaction_fault_id_copy,
                transaction_fault_profile_copy,
                response_sequence_id
            );
            response_ready <= '0';
            wait for 1 ns;
            if SENSITIVITY_ONLY then
                observe_adapted_valid;
            end if;
            assert response_valid = '0' and sample_ready = '1'
                report "B1 response handshake did not release the transaction"
                severity failure;
        end procedure submit_transaction;
    begin
        assert OUTPUT_DIRECTORY'length = 0 or
               (RUN_ID'length > 0 and SCENARIO_ID'length > 0)
            report "B1 CSV output requires non-empty RUN_ID and SCENARIO_ID"
            severity failure;

        emit_unassociated_event(
            EVENT_RUN_START,
            0,
            0,
            now,
            EDGE_PRE_FIRST_RISING
        );

        if SENSITIVITY_ONLY then
            advance_rising_edge;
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
            advance_rising_edge;

            for delay_index in 1 to 3 loop
                profile_set := NORMAL_PROFILES;
                profile_set(0) := delayed_profile(delay_index);
                submit_transaction(
                    std_logic_vector(to_unsigned(16#7600# + delay_index * 16, 16)),
                    profile_set,
                    '1',
                    golden_result(
                        std_logic_vector(to_unsigned(16#7600# + delay_index * 16, 16)),
                        CAL_OFFSET
                    )
                );
                assert transactions(transaction_count).close_cycle =
                           transactions(transaction_count).accepted_cycle + W and
                       replica_records(
                           replica_slot(transaction_count, 0)
                       ).commanded_profile.delay_cycles = delay_index
                    report "B1 sensitivity delay did not retain its absolute timing/profile"
                    severity failure;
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
                    report "B1 sensitivity delayed response was not observed"
                    severity failure;
                assert replica_records(
                           replica_slot(transaction_count, 0)
                       ).adapted_valid_assert_cycle =
                           transactions(transaction_count).accepted_cycle +
                           delay_index
                    report "B1 sensitivity adapted-valid cycle differs from its commanded delay"
                    severity failure;
                submit_transaction(
                    std_logic_vector(to_unsigned(16#7608# + delay_index * 16, 16)),
                    NORMAL_PROFILES,
                    '1',
                    golden_result(
                        std_logic_vector(to_unsigned(16#7608# + delay_index * 16, 16)),
                        CAL_OFFSET
                    )
                );
            end loop;
        else
        advance_rising_edge;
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
        advance_rising_edge;

        submit_transaction(
            x"0000",
            NORMAL_PROFILES,
            '1',
            golden_result(x"0000", CAL_OFFSET)
        );

        profile_set := NORMAL_PROFILES;
        profile_set(0) := data_profile(x"0001");
        submit_transaction(
            x"1234", profile_set, '1',
            golden_result(x"1234", CAL_OFFSET)
        );
        submit_transaction(
            x"2345", NORMAL_PROFILES, '1',
            golden_result(x"2345", CAL_OFFSET)
        );

        profile_set := NORMAL_PROFILES;
        profile_set(1) := data_profile(x"0001");
        submit_transaction(
            x"3456", profile_set, '1',
            golden_result(x"3456", CAL_OFFSET)
        );
        submit_transaction(
            x"4567", NORMAL_PROFILES, '1',
            golden_result(x"4567", CAL_OFFSET)
        );

        profile_set := NORMAL_PROFILES;
        profile_set(2) := data_profile(x"0001");
        submit_transaction(
            x"5678", profile_set, '1',
            golden_result(x"5678", CAL_OFFSET)
        );
        submit_transaction(
            x"6789", NORMAL_PROFILES, '1',
            golden_result(x"6789", CAL_OFFSET)
        );

        for target in replica_index_t loop
            profile_set := NORMAL_PROFILES;
            profile_set(target) := data_profile(x"0001");
            first_persistent_transaction := transaction_count + 1;
            submit_transaction(
                std_logic_vector(to_unsigned(16#7100# + target * 16, 16)),
                profile_set,
                '1',
                golden_result(
                    std_logic_vector(to_unsigned(16#7100# + target * 16, 16)),
                    CAL_OFFSET
                )
            );
            saved_fault_event_id :=
                replica_records(
                    replica_slot(transaction_count, target)
                ).fault_event_id;
            for persistence_index in 1 to 2 loop
                submit_transaction(
                    std_logic_vector(
                        to_unsigned(
                            16#7101# + target * 16 + persistence_index,
                            16
                        )
                    ),
                    profile_set,
                    '1',
                    golden_result(
                        std_logic_vector(
                            to_unsigned(
                                16#7101# + target * 16 + persistence_index,
                                16
                            )
                        ),
                        CAL_OFFSET
                    )
                );
                assert replica_records(
                           replica_slot(transaction_count, target)
                       ).fault_event_id = saved_fault_event_id
                    report "Persistent B1 fault episode changed its event ID"
                    severity failure;
            end loop;
            submit_transaction(
                std_logic_vector(
                    to_unsigned(16#7104# + target * 16, 16)
                ),
                NORMAL_PROFILES,
                '1',
                golden_result(
                    std_logic_vector(
                        to_unsigned(16#7104# + target * 16, 16)
                    ),
                    CAL_OFFSET
                )
            );
            assert transaction_count = first_persistent_transaction + 3
                report "B1 persistent-fault scenario transaction count is incorrect"
                severity failure;
        end loop;

        for target in replica_index_t loop
            profile_set := NORMAL_PROFILES;
            profile_set(target) := suppression_profile;
            submit_transaction(
                std_logic_vector(to_unsigned(16#7400# + target, 16)),
                profile_set,
                '1',
                golden_result(
                    std_logic_vector(to_unsigned(16#7400# + target, 16)),
                    CAL_OFFSET
                )
            );
            submit_transaction(
                std_logic_vector(to_unsigned(16#7410# + target, 16)),
                NORMAL_PROFILES,
                '1',
                golden_result(
                    std_logic_vector(to_unsigned(16#7410# + target, 16)),
                    CAL_OFFSET
                )
            );
        end loop;

        for target in replica_index_t loop
            profile_set := NORMAL_PROFILES;
            profile_set(target) := stale_profile(x"0001");
            submit_transaction(
                std_logic_vector(to_unsigned(16#7500# + target, 16)),
                profile_set,
                '1',
                golden_result(
                    std_logic_vector(to_unsigned(16#7500# + target, 16)),
                    CAL_OFFSET
                )
            );
            submit_transaction(
                std_logic_vector(to_unsigned(16#7510# + target, 16)),
                NORMAL_PROFILES,
                '1',
                golden_result(
                    std_logic_vector(to_unsigned(16#7510# + target, 16)),
                    CAL_OFFSET
                )
            );
        end loop;

        profile_set := NORMAL_PROFILES;
        profile_set(0) := delayed_profile(W - 1);
        submit_transaction(
            x"7600", profile_set, '1',
            golden_result(x"7600", CAL_OFFSET)
        );
        submit_transaction(
            x"7610", NORMAL_PROFILES, '1',
            golden_result(x"7610", CAL_OFFSET)
        );

        profile_set := NORMAL_PROFILES;
        profile_set(0) := delayed_profile(W);
        submit_transaction(
            x"7620", profile_set, '1',
            golden_result(x"7620", CAL_OFFSET)
        );
        assert replica_records(
                   replica_slot(transaction_count, 0)
               ).adapted_valid_asserted and
               replica_records(
                   replica_slot(transaction_count, 0)
               ).adapted_valid_assert_cycle =
                   transactions(transaction_count).close_cycle
            report "B1 boundary delayed-validity observation was not captured at close"
            severity failure;
        submit_transaction(
            x"7630", NORMAL_PROFILES, '1',
            golden_result(x"7630", CAL_OFFSET)
        );

        profile_set := NORMAL_PROFILES;
        profile_set(0) := data_profile(x"0001");
        profile_set(1) := data_profile(x"0002");
        profile_set(2) := data_profile(x"0004");
        submit_transaction(
            x"7700", profile_set, '0', (others => '0')
        );
        submit_transaction(
            x"7710", NORMAL_PROFILES, '1',
            golden_result(x"7710", CAL_OFFSET)
        );

        profile_set := NORMAL_PROFILES;
        profile_set(1) := suppression_profile;
        profile_set(2) := suppression_profile;
        submit_transaction(
            x"7800", profile_set, '0', (others => '0')
        );
        submit_transaction(
            x"7810", NORMAL_PROFILES, '1',
            golden_result(x"7810", CAL_OFFSET)
        );

        submit_transaction(
            x"7F00", NORMAL_PROFILES, '1',
            golden_result(x"7F00", CAL_OFFSET)
        );
        submit_transaction(
            x"FFF0", NORMAL_PROFILES, '1',
            golden_result(x"FFF0", CAL_OFFSET)
        );
        submit_transaction(
            x"FFF1", NORMAL_PROFILES, '1',
            golden_result(x"FFF1", CAL_OFFSET)
        );
        submit_transaction(
            x"FFFF", NORMAL_PROFILES, '1',
            golden_result(x"FFFF", CAL_OFFSET)
        );
        end if;

        assert ((SENSITIVITY_ONLY and transaction_count = 6) or
                (not SENSITIVITY_ONLY and transaction_count = 43)) and
               replica_record_count = transaction_count * REPLICA_COUNT
            report "B1 directed suite ended with unexpected record counts"
            severity failure;
        assert activation_count = restoration_count and
               activation_count = episode_count and
               ((SENSITIVITY_ONLY and episode_count = 3) or
                (not SENSITIVITY_ONLY and W = 1 and episode_count = 18) or
                (not SENSITIVITY_ONLY and
                (W > 1 and episode_count = 19))
               )
            report "B1 fault episodes were not restored exactly once"
            severity failure;
        for transaction_index in 1 to transaction_count loop
            assert transactions(transaction_index).transaction_index =
                       transaction_index and
                   transactions(transaction_index).close_observed and
                   transactions(transaction_index).close_cycle =
                       transactions(transaction_index).accepted_cycle + W and
                   transactions(transaction_index).response_produced and
                   transactions(transaction_index).response_handshake and
                   transactions(transaction_index).terminal_status =
                       TX_RESPONSE_HANDSHAKEN
                report "B1 transaction record is incomplete or non-monotonic"
                severity failure;
            assert replica_records(replica_slot(transaction_index, 0)).
                       replica_index = 0 and
                   replica_records(replica_slot(transaction_index, 1)).
                       replica_index = 1 and
                   replica_records(replica_slot(transaction_index, 2)).
                       replica_index = 2
                report "B1 replica rows are not exactly A/B/C"
                severity failure;
        end loop;
        for event_index in 1 to event_count loop
            assert events(event_index).event_index = event_index and
                   events(event_index).observation_id > 0
                report "B1 event indexing or observation identity is invalid"
                severity failure;
            if events(event_index).event_kind = EVENT_REQUEST_ACCEPT then
                request_accept_event_count := request_accept_event_count + 1;
                assert events(event_index).fault_event_id = 0 and
                       events(event_index).transaction_index > 0
                    report "B1 REQUEST_ACCEPT must remain unassociated"
                    severity failure;
            end if;
            if event_index > 1 and
               events(event_index).observation_id =
                   events(event_index - 1).observation_id then
                assert events(event_index).event_kind =
                           events(event_index - 1).event_kind and
                       events(event_index).transaction_index =
                           events(event_index - 1).transaction_index
                    report "B1 association rows do not share one observation"
                    severity failure;
            end if;
        end loop;
        assert request_accept_event_count = transaction_count
            report "B1 accepted requests and REQUEST_ACCEPT events differ"
            severity failure;
        for lane in replica_index_t loop
            assert not active_fault(lane)
                report "B1 run ended with an unrestored fault episode"
                severity failure;
        end loop;
        emit_unassociated_event(
            EVENT_RUN_END,
            cycle_count,
            0,
            now,
            EDGE_BETWEEN_EDGES
        );

        if OUTPUT_DIRECTORY'length > 0 then
            file_open(
                transactions_open_status,
                transactions_file,
                OUTPUT_DIRECTORY & "/transactions.csv",
                write_mode
            );
            assert transactions_open_status = open_ok
                report "Unable to open B1 transactions.csv"
                severity failure;
            file_open(
                replica_open_status,
                replica_records_file,
                OUTPUT_DIRECTORY & "/replica_records.csv",
                write_mode
            );
            assert replica_open_status = open_ok
                report "Unable to open B1 replica_records.csv"
                severity failure;
            file_open(
                events_open_status,
                events_file,
                OUTPUT_DIRECTORY & "/events.csv",
                write_mode
            );
            assert events_open_status = open_ok
                report "Unable to open B1 events.csv"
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
                append_field(
                    output_line,
                    first_field,
                    decimal_text(transaction_value.transaction_index)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(transaction_value.request_sequence_id)
                );
                append_field(
                    output_line,
                    first_field,
                    decimal_text(transaction_value.accepted_cycle)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(transaction_value.accepted_sample)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(transaction_value.golden_result_value)
                );
                append_field(output_line, first_field, "1");
                append_field(
                    output_line,
                    first_field,
                    decimal_text(transaction_value.response_production_cycle)
                );
                append_field(output_line, first_field, "1");
                append_field(
                    output_line,
                    first_field,
                    decimal_text(transaction_value.response_handshake_cycle)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(transaction_value.response_sequence_id)
                );
                append_field(
                    output_line,
                    first_field,
                    bit_text(transaction_value.result_valid_value)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(transaction_value.result_data_value)
                );
                append_field(
                    output_line,
                    first_field,
                    quality_text(transaction_value.result_quality_value)
                );
                append_field(output_line, first_field, "NA");
                append_field(output_line, first_field, "NA");
                append_field(output_line, first_field, "NA");
                if transaction_value.close_observed then
                    append_field(
                        output_line,
                        first_field,
                        decimal_text(transaction_value.close_cycle)
                    );
                else
                    append_field(output_line, first_field, "NA");
                end if;
                for unavailable_state_field in 1 to 10 loop
                    append_field(output_line, first_field, "NA");
                end loop;
                append_field(
                    output_line,
                    first_field,
                    boolean_text(transaction_value.reset_aborted)
                );
                if transaction_value.reset_aborted then
                    append_field(
                        output_line,
                        first_field,
                        decimal_text(transaction_value.reset_abort_cycle)
                    );
                else
                    append_field(output_line, first_field, "NA");
                end if;
                append_field(
                    output_line,
                    first_field,
                    terminal_status_text(transaction_value.terminal_status)
                );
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
                    append_field(
                        output_line,
                        first_field,
                        identifier_text("FE", replica_value.fault_event_id)
                    );
                end if;
                append_field(
                    output_line,
                    first_field,
                    decimal_text(replica_value.transaction_index)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(replica_value.request_sequence_id)
                );
                append_field(
                    output_line,
                    first_field,
                    replica_name(replica_value.replica_index)
                );
                append_field(output_line, first_field, "1");
                append_field(
                    output_line,
                    first_field,
                    command_fault_type_text(
                        replica_value.commanded_profile.fault_type
                    )
                );
                append_field(
                    output_line,
                    first_field,
                    bit_text(replica_value.commanded_profile.enabled)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(replica_value.commanded_profile.data_xor_mask)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(
                        replica_value.commanded_profile.sequence_xor_mask
                    )
                );
                append_field(
                    output_line,
                    first_field,
                    decimal_text(
                        replica_value.commanded_profile.delay_cycles
                    )
                );
                append_field(
                    output_line,
                    first_field,
                    bit_text(replica_value.raw_valid)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(replica_value.raw_sequence_id)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(replica_value.raw_data)
                );
                append_field(
                    output_line,
                    first_field,
                    bit_text(replica_value.adapted_valid)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(replica_value.adapted_sequence_id)
                );
                append_field(
                    output_line,
                    first_field,
                    hex16_text(replica_value.adapted_data)
                );
                append_field(
                    output_line,
                    first_field,
                    decimal_text(replica_value.record_sample_cycle)
                );
                if replica_value.adapted_valid_asserted then
                    append_field(
                        output_line,
                        first_field,
                        decimal_text(
                            replica_value.adapted_valid_assert_cycle
                        )
                    );
                else
                    append_field(output_line, first_field, "NA");
                end if;
                writeline(replica_records_file, output_line);
            end loop;

            for output_event_index in 1 to event_count loop
                event_value := events(output_event_index);
                first_field := true;
                append_field(output_line, first_field, RUN_ID);
                append_field(
                    output_line,
                    first_field,
                    identifier_text("OB", event_value.observation_id)
                );
                if event_value.fault_event_id = 0 then
                    append_field(output_line, first_field, "NA");
                else
                    append_field(
                        output_line,
                        first_field,
                        identifier_text("FE", event_value.fault_event_id)
                    );
                end if;
                append_field(
                    output_line,
                    first_field,
                    decimal_text(event_value.event_index)
                );
                append_field(
                    output_line,
                    first_field,
                    decimal_text(event_value.cycle_index)
                );
                append_field(
                    output_line,
                    first_field,
                    time'image(event_value.simulation_time)
                );
                append_field(
                    output_line,
                    first_field,
                    edge_phase_text(event_value.edge_phase)
                );
                if event_value.transaction_index = 0 then
                    append_field(output_line, first_field, "NA");
                else
                    append_field(
                        output_line,
                        first_field,
                        decimal_text(event_value.transaction_index)
                    );
                end if;
                append_field(
                    output_line,
                    first_field,
                    event_type_text(event_value.event_kind)
                );
                append_field(
                    output_line,
                    first_field,
                    replica_name(event_value.replica_index)
                );
                if event_value.fault_event_id = 0 then
                    append_field(output_line, first_field, "NA");
                else
                    append_field(
                        output_line,
                        first_field,
                        logical_fault_type_text(event_value.fault_profile)
                    );
                end if;
                append_field(output_line, first_field, "NA");
                if event_value.event_kind = EVENT_RESPONSE_PRODUCTION or
                   event_value.event_kind = EVENT_RESPONSE_HANDSHAKE then
                    append_field(
                        output_line,
                        first_field,
                        hex16_text(event_value.response_sequence_id)
                    );
                else
                    append_field(output_line, first_field, "NA");
                end if;
                for unavailable_event_field in 1 to 8 loop
                    append_field(output_line, first_field, "NA");
                end loop;
                append_field(output_line, first_field, "NA");
                writeline(events_file, output_line);
            end loop;

            file_close(transactions_file);
            file_close(replica_records_file);
            file_close(events_file);
        end if;

        report "B1 STATIC TMR DIRECTED TESTS PASSED"
            severity note;
        simulation_done <= '1';
        wait;
    end process stimulus;
end architecture test;
