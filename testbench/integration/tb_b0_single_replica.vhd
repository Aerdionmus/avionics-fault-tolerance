library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.avft_types_pkg.all;

entity tb_b0_single_replica is
    generic (
        CAL_OFFSET      : natural range 0 to 65535 := 16;
        OUTPUT_DIRECTORY : string := "";
        RUN_ID           : string := "";
        SCENARIO_ID      : string := ""
    );
end entity tb_b0_single_replica;

architecture test of tb_b0_single_replica is
    constant PROFILE_ID                 : string := "B0";
    constant MAX_TRANSACTIONS           : positive := 32;
    constant MAX_EVENTS                 : positive := 256;
    constant DATA_FAULT_TYPE            : std_logic_vector(1 downto 0) := "01";
    constant SUPPRESS_FAULT_TYPE        : std_logic_vector(1 downto 0) := "10";
    constant STALE_FAULT_TYPE           : std_logic_vector(1 downto 0) := "11";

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
        response_produced          : boolean;
        response_production_cycle  : natural;
        response_handshake         : boolean;
        response_handshake_cycle   : natural;
        response_sequence_id       : std_logic_vector(15 downto 0);
        result_valid_value         : std_logic;
        result_data_value          : std_logic_vector(15 downto 0);
        result_quality_value       : std_logic_vector(1 downto 0);
        terminal_status            : transaction_terminal_t;
    end record transaction_record_t;

    constant EMPTY_TRANSACTION : transaction_record_t := (
        transaction_index         => 0,
        accepted_cycle            => 0,
        request_sequence_id       => (others => '0'),
        accepted_sample           => (others => '0'),
        golden_result_value       => (others => '0'),
        response_produced         => false,
        response_production_cycle => 0,
        response_handshake        => false,
        response_handshake_cycle  => 0,
        response_sequence_id      => (others => '0'),
        result_valid_value        => '0',
        result_data_value         => (others => '0'),
        result_quality_value      => "00",
        terminal_status           => TX_OPEN
    );

    type transaction_buffer_t is array (1 to MAX_TRANSACTIONS) of
        transaction_record_t;

    type replica_record_t is record
        transaction_index          : natural;
        request_sequence_id        : std_logic_vector(15 downto 0);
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

    type replica_record_buffer_t is array (1 to MAX_TRANSACTIONS) of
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
        replica_is_r0        : boolean;
        fault_profile        : fault_profile_t;
        response_sequence_id : std_logic_vector(15 downto 0);
    end record event_record_t;

    constant EMPTY_EVENT : event_record_t := (
        event_index          => 0,
        observation_id       => 0,
        fault_event_id       => 0,
        cycle_index          => 0,
        transaction_index   => 0,
        simulation_time      => 0 ns,
        edge_phase           => EDGE_BETWEEN_EDGES,
        event_kind           => EVENT_RUN_START,
        replica_is_r0        => false,
        fault_profile        => NORMAL_PROFILE,
        response_sequence_id => (others => '0')
    );

    type event_buffer_t is array (1 to MAX_EVENTS) of event_record_t;

    type service_state_t is (B0_IDLE, B0_WAIT_RESULT, B0_RESPONSE_HELD);

    signal clk                   : std_logic := '0';
    signal rst_n                 : std_logic := '1';
    signal sample_valid          : std_logic := '0';
    signal sample_ready          : std_logic;
    signal sample_data           : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal sample_sequence_id    : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal request_accept        : std_logic;
    signal captured_sample_data  : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal captured_sequence_id  : std_logic_vector(15 downto 0) :=
        (others => '0');

    signal raw_valid             : std_logic;
    signal raw_sequence_id       : std_logic_vector(15 downto 0);
    signal raw_data              : std_logic_vector(15 downto 0);
    signal fault_enable          : std_logic := '0';
    signal fault_type            : std_logic_vector(1 downto 0) := "00";
    signal data_xor_mask         : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal sequence_xor_mask     : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal delay_cycles          : natural range 0 to 255 := 0;
    signal adapted_valid         : std_logic;
    signal adapted_sequence_id   : std_logic_vector(15 downto 0);
    signal adapted_data          : std_logic_vector(15 downto 0);

    signal response_ready        : std_logic := '0';
    signal response_valid        : std_logic := '0';
    signal response_sequence_id  : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal result_valid          : std_logic := '0';
    signal result_data           : std_logic_vector(15 downto 0) :=
        (others => '0');
    signal result_quality        : result_quality_t := RESULT_QUALITY_NOMINAL;
    signal service_state         : service_state_t := B0_IDLE;
    signal simulation_done       : std_logic := '0';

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

    function identifier_text(
        prefix_value : string;
        identifier_value : natural
    ) return string is
        variable digits          : string(1 to 32);
        variable result_value    : string(1 to 40);
        variable digit_count     : natural := 0;
        variable output_position : natural := 1;
        variable remaining_value : natural := identifier_value;
        variable character_code  : natural;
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
                character_code := character'pos(digits(digit_index));
                digits(digit_index) :=
                    digits(digit_count - digit_index + 1);
                digits(digit_count - digit_index + 1) :=
                    character'val(character_code);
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
                assert false report "Non-binary value in B0 CSV record"
                    severity failure;
                return "NA";
        end case;
    end function bit_text;

    function binary_text(value : std_logic_vector) return string is
        variable result_value : string(1 to value'length);
        variable output_index : natural := 1;
    begin
        for bit_index in value'range loop
            case value(bit_index) is
                when '0' => result_value(output_index) := '0';
                when '1' => result_value(output_index) := '1';
                when others =>
                    assert false report "Non-binary vector in B0 CSV record"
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
                assert false report "Non-binary hexadecimal B0 CSV value"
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
                assert false report "Unknown B0 adapter fault type"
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
                assert false report "Unknown B0 logical fault type"
                    severity failure;
                return "NA";
        end case;
    end function logical_fault_type_text;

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
            when TX_RESPONSE_HANDSHAKEN =>
                return "RESPONSE_HANDSHAKEN";
            when TX_RESET_ABORTED_BEFORE_PRODUCTION =>
                return "RESET_ABORTED_BEFORE_PRODUCTION";
            when TX_RESET_ABORTED_AFTER_PRODUCTION =>
                return "RESET_ABORTED_AFTER_PRODUCTION_BEFORE_HANDSHAKE";
            when TX_PRODUCED_UNCONSUMED_AT_RUN_END =>
                return "PRODUCED_UNCONSUMED_AT_RUN_END";
            when TX_NO_RESPONSE_AT_RUN_END =>
                return "NO_RESPONSE_AT_RUN_END";
            when TX_OPEN =>
                assert false report "Open B0 transaction cannot be written"
                    severity failure;
                return "NA";
        end case;
    end function terminal_status_text;

begin
    request_accept <= sample_valid and sample_ready and rst_n;
    sample_ready <= '1' when rst_n = '1' and service_state = B0_IDLE else '0';

    u_processing_replica_r0 : entity work.processing_replica
        generic map (
            CAL_OFFSET => CAL_OFFSET
        )
        port map (
            sample_data         => captured_sample_data,
            sample_sequence_id  => captured_sequence_id,
            replica_valid       => raw_valid,
            replica_sequence_id => raw_sequence_id,
            replica_data        => raw_data
        );

    u_fault_adapter_r0 : entity work.tb_record_fault_adapter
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

    clock_generator : process
    begin
        while simulation_done = '0' loop
            wait on simulation_done for 5 ns;
            exit when simulation_done = '1';
            clk <= not clk;
        end loop;
        wait;
    end process clock_generator;

    b0_response_path : process (clk)
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                service_state        <= B0_IDLE;
                captured_sample_data <= (others => '0');
                captured_sequence_id <= (others => '0');
                response_valid       <= '0';
                response_sequence_id <= (others => '0');
                result_valid         <= '0';
                result_data          <= (others => '0');
                result_quality       <= RESULT_QUALITY_NOMINAL;
            else
                case service_state is
                    when B0_IDLE =>
                        if request_accept = '1' then
                            captured_sample_data <= sample_data;
                            captured_sequence_id <= sample_sequence_id;
                            service_state <= B0_WAIT_RESULT;
                        end if;

                    when B0_WAIT_RESULT =>
                        response_sequence_id <= captured_sequence_id;
                        response_valid <= '1';
                        if adapted_valid = '1' and
                           adapted_sequence_id = captured_sequence_id then
                            result_valid <= '1';
                            result_data <= adapted_data;
                            result_quality <= RESULT_QUALITY_NOMINAL;
                        else
                            result_valid <= '0';
                            result_data <= (others => '0');
                            result_quality <= RESULT_QUALITY_INVALID;
                        end if;
                        service_state <= B0_RESPONSE_HELD;

                    when B0_RESPONSE_HELD =>
                        if response_ready = '1' then
                            response_valid <= '0';
                            service_state <= B0_IDLE;
                        end if;
                end case;
            end if;
        end if;
    end process b0_response_path;

    stimulus : process
        variable cycle_count                 : natural := 0;
        variable first_rising_seen           : boolean := false;
        variable transaction_count           : natural := 0;
        variable replica_count               : natural := 0;
        variable event_count                 : natural := 0;
        variable next_event_index            : natural := 0;
        variable observation_count           : natural := 0;
        variable next_fault_event_id         : natural := 0;
        variable transactions                : transaction_buffer_t;
        variable replica_records             : replica_record_buffer_t;
        variable events                      : event_buffer_t;
        variable active_fault                : boolean := false;
        variable active_fault_id             : natural := 0;
        variable active_fault_profile        : fault_profile_t := NORMAL_PROFILE;
        variable transaction_fault_id        : natural := 0;
        variable transaction_fault_profile   : fault_profile_t := NORMAL_PROFILE;
        variable event_value                 : event_record_t;
        variable transaction_value           : transaction_record_t;
        variable replica_value               : replica_record_t;
        variable run_response_data           : std_logic_vector(15 downto 0);
        variable expected_golden             : std_logic_vector(15 downto 0);
        variable expected_adapted_data       : std_logic_vector(15 downto 0);
        variable expected_adapted_sequence   : std_logic_vector(15 downto 0);
        variable expected_adapter_valid      : std_logic;
        variable saved_fault_event_id        : natural;
        variable activation_count            : natural := 0;
        variable restoration_count           : natural := 0;
        variable request_accept_event_count  : natural := 0;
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

        procedure emit_event(
            constant event_kind_value : in event_kind_t;
            constant event_cycle      : in natural;
            constant event_transaction : in natural;
            constant event_time       : in time;
            constant event_phase      : in edge_phase_t;
            constant fault_id         : in natural;
            constant replica_is_r0_value : in boolean;
            constant profile_value    : in fault_profile_t;
            constant response_sequence : in std_logic_vector(15 downto 0)
        ) is
        begin
            assert event_count < MAX_EVENTS
                report "B0 event buffer capacity exceeded"
                severity failure;
            event_count := event_count + 1;
            observation_count := observation_count + 1;
            next_event_index := next_event_index + 1;
            event_value := EMPTY_EVENT;
            event_value.event_index := next_event_index;
            event_value.observation_id := observation_count;
            event_value.fault_event_id := fault_id;
            event_value.cycle_index := event_cycle;
            event_value.transaction_index := event_transaction;
            event_value.simulation_time := event_time;
            event_value.edge_phase := event_phase;
            event_value.event_kind := event_kind_value;
            event_value.replica_is_r0 := replica_is_r0_value;
            event_value.fault_profile := profile_value;
            event_value.response_sequence_id := response_sequence;
            events(event_count) := event_value;
        end procedure emit_event;

        procedure observe_adapted_valid is
        begin
            if not replica_records(transaction_count).
                       adapted_valid_asserted and adapted_valid = '1' then
                replica_records(transaction_count).adapted_valid_asserted :=
                    true;
                replica_records(transaction_count).
                    adapted_valid_assert_cycle := cycle_count;
                emit_event(
                    EVENT_ADAPTED_VALID_ASSERT,
                    cycle_count,
                    transaction_count,
                    now,
                    EDGE_POST_RISING_SETTLED,
                    transaction_fault_id,
                    true,
                    transaction_fault_profile,
                    (others => '0')
                );
            end if;
        end procedure observe_adapted_valid;

        procedure submit_transaction(
            constant sample_value : in std_logic_vector(15 downto 0);
            constant sequence_value : in std_logic_vector(15 downto 0);
            constant profile_value : in fault_profile_t;
            constant expected_valid : in std_logic;
            constant expected_data : in std_logic_vector(15 downto 0)
        ) is
            variable lane_fault_id      : natural;
            variable accepted_sample    : std_logic_vector(15 downto 0);
            variable accepted_sequence  : std_logic_vector(15 downto 0);
            variable accepted_profile   : fault_profile_t;
        begin
            wait until falling_edge(clk);
            assert sample_ready = '1' and response_valid = '0' and
                   response_ready = '0'
                report "B0 attempted a request before the previous handshake completed"
                severity failure;

            fault_enable <= profile_value.enabled;
            fault_type <= profile_value.fault_type;
            data_xor_mask <= profile_value.data_xor_mask;
            sequence_xor_mask <= profile_value.sequence_xor_mask;
            delay_cycles <= profile_value.delay_cycles;
            sample_data <= sample_value;
            sample_sequence_id <= sequence_value;
            sample_valid <= '1';
            wait for 1 ns;

            assert fault_enable = profile_value.enabled and
                   fault_type = profile_value.fault_type and
                   data_xor_mask = profile_value.data_xor_mask and
                   sequence_xor_mask = profile_value.sequence_xor_mask and
                   delay_cycles = profile_value.delay_cycles and
                   request_accept = '1'
                report "B0 fault controls/request were not ready before acceptance"
                severity failure;

            advance_rising_edge;
            assert rst_n = '1' and sample_valid = '1' and
                   sample_ready = '1' and request_accept = '1' and
                   sample_data = sample_value and
                   sample_sequence_id = sequence_value
                report "B0 request was not accepted at its rising edge"
                severity failure;
            accepted_sample := sample_data;
            accepted_sequence := sample_sequence_id;
            accepted_profile.enabled := fault_enable;
            accepted_profile.fault_type := fault_type;
            accepted_profile.data_xor_mask := data_xor_mask;
            accepted_profile.sequence_xor_mask := sequence_xor_mask;
            accepted_profile.delay_cycles := delay_cycles;
            assert same_profile(accepted_profile, profile_value)
                report "B0 captured adapter profile differs from pre-edge controls"
                severity failure;
            assert transaction_count < MAX_TRANSACTIONS
                report "B0 transaction buffer capacity exceeded"
                severity failure;

            transaction_count := transaction_count + 1;
            replica_count := replica_count + 1;
            assert replica_count = transaction_count
                report "B0 must create exactly one replica row per request"
                severity failure;

            transaction_value := EMPTY_TRANSACTION;
            transaction_value.transaction_index := transaction_count;
            transaction_value.accepted_cycle := cycle_count;
            transaction_value.request_sequence_id := accepted_sequence;
            transaction_value.accepted_sample := accepted_sample;
            transaction_value.golden_result_value :=
                golden_result(accepted_sample, CAL_OFFSET);
            transaction_value.terminal_status := TX_OPEN;
            transactions(transaction_count) := transaction_value;

            emit_event(
                EVENT_REQUEST_ACCEPT,
                cycle_count,
                transaction_count,
                now,
                EDGE_PRE_RISING,
                0,
                false,
                NORMAL_PROFILE,
                (others => '0')
            );
            assert events(event_count).fault_event_id = 0 and
                   events(event_count).replica_is_r0 = false
                report "B0 REQUEST_ACCEPT must be transaction-level and unassociated"
                severity failure;

            lane_fault_id := 0;
            if active_fault then
                if is_normal_profile(accepted_profile) then
                    emit_event(
                        EVENT_FAULT_RESTORATION,
                        cycle_count,
                        transaction_count,
                        now,
                        EDGE_PRE_RISING,
                        active_fault_id,
                        true,
                        active_fault_profile,
                        (others => '0')
                    );
                    restoration_count := restoration_count + 1;
                    active_fault := false;
                    active_fault_id := 0;
                    active_fault_profile := NORMAL_PROFILE;
                else
                    assert same_profile(accepted_profile, active_fault_profile)
                        report "B0 fault profile changed without normal restoration"
                        severity failure;
                    lane_fault_id := active_fault_id;
                end if;
            elsif not is_normal_profile(accepted_profile) then
                assert next_fault_event_id < MAX_EVENTS
                    report "B0 fault-event ID capacity exceeded"
                    severity failure;
                next_fault_event_id := next_fault_event_id + 1;
                lane_fault_id := next_fault_event_id;
                active_fault := true;
                active_fault_id := lane_fault_id;
                active_fault_profile := accepted_profile;
                emit_event(
                    EVENT_FAULT_ACTIVATION,
                    cycle_count,
                    transaction_count,
                    now,
                    EDGE_PRE_RISING,
                    lane_fault_id,
                    true,
                    accepted_profile,
                    (others => '0')
                );
                activation_count := activation_count + 1;
            end if;
            transaction_fault_id := lane_fault_id;
            if lane_fault_id /= 0 then
                transaction_fault_profile := accepted_profile;
            else
                transaction_fault_profile := NORMAL_PROFILE;
            end if;

            sample_valid <= '0';
            wait for 1 ns;
            assert captured_sample_data = accepted_sample and
                   captured_sequence_id = accepted_sequence
                report "B0 accepted sample/sequence did not settle into the single lane"
                severity failure;
            assert raw_valid = '1' and
                   raw_sequence_id = accepted_sequence and
                   raw_data = golden_result(accepted_sample, CAL_OFFSET)
                report "B0 raw processing-replica record is incorrect"
                severity failure;

            replica_value := EMPTY_REPLICA_RECORD;
            replica_value.transaction_index := transaction_count;
            replica_value.request_sequence_id := accepted_sequence;
            replica_value.fault_event_id := lane_fault_id;
            replica_value.commanded_profile := accepted_profile;
            replica_value.raw_valid := raw_valid;
            replica_value.raw_sequence_id := raw_sequence_id;
            replica_value.raw_data := raw_data;
            replica_value.adapted_valid := adapted_valid;
            replica_value.adapted_sequence_id := adapted_sequence_id;
            replica_value.adapted_data := adapted_data;
            replica_value.record_sample_cycle := cycle_count;
            replica_value.adapted_valid_asserted := false;
            replica_value.adapted_valid_assert_cycle := 0;
            replica_records(transaction_count) := replica_value;

            expected_golden := golden_result(accepted_sample, CAL_OFFSET);
            expected_adapted_data := expected_golden;
            expected_adapted_sequence := accepted_sequence;
            expected_adapter_valid := '1';
            if accepted_profile.enabled = '1' then
                case accepted_profile.fault_type is
                    when DATA_FAULT_TYPE =>
                        expected_adapted_data :=
                            expected_golden xor accepted_profile.data_xor_mask;
                    when SUPPRESS_FAULT_TYPE =>
                        expected_adapter_valid := '0';
                    when STALE_FAULT_TYPE =>
                        expected_adapted_sequence :=
                            accepted_sequence xor
                            accepted_profile.sequence_xor_mask;
                    when others =>
                        null;
                end case;
            end if;
            assert adapted_valid = expected_adapter_valid and
                   adapted_sequence_id = expected_adapted_sequence and
                   adapted_data = expected_adapted_data
                report "B0 adapted record does not match the captured adapter profile"
                severity failure;

            observe_adapted_valid;
            if expected_valid = '1' then
                assert adapted_valid = '1' and
                       adapted_sequence_id = accepted_sequence and
                       expected_data = expected_adapted_data
                    report "B0 expected a trustworthy record that the lane did not provide"
                    severity failure;
            else
                assert adapted_valid = '0' or
                       adapted_sequence_id /= accepted_sequence
                    report "B0 invalid-result case still has a trustworthy lane record"
                    severity failure;
            end if;

            advance_rising_edge;
            wait for 1 ns;
            observe_adapted_valid;
            expected_golden := golden_result(accepted_sample, CAL_OFFSET);
            if expected_valid = '1' then
                run_response_data := expected_data;
            else
                run_response_data := (others => '0');
            end if;
            assert response_valid = '1' and
                   response_sequence_id = accepted_sequence and
                   result_valid = expected_valid and
                   result_data = run_response_data
                report "B0 response record differs from its single-lane expectation"
                severity failure;
            if expected_valid = '1' then
                assert result_quality = RESULT_QUALITY_NOMINAL
                    report "Valid B0 response did not have nominal quality"
                    severity failure;
            else
                assert result_quality = RESULT_QUALITY_INVALID
                    report "Invalid B0 response did not have invalid quality"
                    severity failure;
            end if;

            assert not transactions(transaction_count).response_produced
                report "B0 observed duplicate response production"
                severity failure;
            transactions(transaction_count).response_produced := true;
            transactions(transaction_count).response_production_cycle :=
                cycle_count;
            transactions(transaction_count).response_sequence_id :=
                response_sequence_id;
            transactions(transaction_count).result_valid_value := result_valid;
            transactions(transaction_count).result_data_value := result_data;
            transactions(transaction_count).result_quality_value := result_quality;
            emit_event(
                EVENT_RESPONSE_PRODUCTION,
                cycle_count,
                transaction_count,
                now,
                EDGE_POST_RISING_SETTLED,
                transaction_fault_id,
                transaction_fault_id /= 0,
                transaction_fault_profile,
                response_sequence_id
            );

            wait until falling_edge(clk);
            assert response_valid = '1'
                report "B0 response_valid was not held while awaiting a handshake"
                severity failure;
            response_ready <= '1';

            advance_rising_edge;
            assert response_valid = '1' and response_ready = '1' and rst_n = '1'
                report "B0 response handshake conditions were not met"
                severity failure;
            assert transactions(transaction_count).response_produced and
                   not transactions(transaction_count).response_handshake
                report "B0 observed a handshake before production or more than once"
                severity failure;
            emit_event(
                EVENT_RESPONSE_HANDSHAKE,
                cycle_count,
                transaction_count,
                now,
                EDGE_PRE_RISING,
                transaction_fault_id,
                transaction_fault_id /= 0,
                transaction_fault_profile,
                response_sequence_id
            );
            transactions(transaction_count).response_handshake := true;
            transactions(transaction_count).response_handshake_cycle :=
                cycle_count;
            transactions(transaction_count).terminal_status :=
                TX_RESPONSE_HANDSHAKEN;

            response_ready <= '0';
            wait for 1 ns;
            assert response_valid = '0' and sample_ready = '1'
                report "B0 did not complete the response handshake"
                severity failure;
        end procedure submit_transaction;
    begin
        assert OUTPUT_DIRECTORY'length = 0 or
               (RUN_ID'length > 0 and SCENARIO_ID'length > 0)
            report "B0 CSV output requires non-empty RUN_ID and SCENARIO_ID"
            severity failure;

        emit_event(
            EVENT_RUN_START,
            0,
            0,
            now,
            EDGE_PRE_FIRST_RISING,
            0,
            false,
            NORMAL_PROFILE,
            (others => '0')
        );

        advance_rising_edge;
        wait until falling_edge(clk);
        rst_n <= '0';
        emit_event(
            EVENT_RESET_ASSERTED,
            cycle_count,
            0,
            now,
            EDGE_FALLING,
            0,
            false,
            NORMAL_PROFILE,
            (others => '0')
        );
        advance_rising_edge;
        wait until falling_edge(clk);
        rst_n <= '1';
        emit_event(
            EVENT_RESET_DEASSERTED,
            cycle_count,
            0,
            now,
            EDGE_FALLING,
            0,
            false,
            NORMAL_PROFILE,
            (others => '0')
        );
        wait for 1 ns;

        submit_transaction(
            x"0000", x"B000", NORMAL_PROFILE, '1',
            golden_result(x"0000", CAL_OFFSET)
        );
        submit_transaction(
            x"1234", x"B001",
            (
                enabled           => '1',
                fault_type        => DATA_FAULT_TYPE,
                data_xor_mask     => x"0001",
                sequence_xor_mask => x"0000",
                delay_cycles      => 0
            ),
            '1',
            golden_result(x"1234", CAL_OFFSET) xor x"0001"
        );
        submit_transaction(
            x"2345", x"B002", NORMAL_PROFILE, '1',
            golden_result(x"2345", CAL_OFFSET)
        );

        submit_transaction(
            x"3456", x"B003",
            (
                enabled           => '1',
                fault_type        => DATA_FAULT_TYPE,
                data_xor_mask     => x"0001",
                sequence_xor_mask => x"0000",
                delay_cycles      => 0
            ),
            '1',
            golden_result(x"3456", CAL_OFFSET) xor x"0001"
        );
        saved_fault_event_id :=
            replica_records(transaction_count).fault_event_id;
        submit_transaction(
            x"4567", x"B004",
            (
                enabled           => '1',
                fault_type        => DATA_FAULT_TYPE,
                data_xor_mask     => x"0001",
                sequence_xor_mask => x"0000",
                delay_cycles      => 0
            ),
            '1',
            golden_result(x"4567", CAL_OFFSET) xor x"0001"
        );
        assert replica_records(transaction_count).fault_event_id =
               saved_fault_event_id
            report "Persistent B0 corruption did not retain its fault-event ID"
            severity failure;
        submit_transaction(
            x"5678", x"B005",
            (
                enabled           => '1',
                fault_type        => DATA_FAULT_TYPE,
                data_xor_mask     => x"0001",
                sequence_xor_mask => x"0000",
                delay_cycles      => 0
            ),
            '1',
            golden_result(x"5678", CAL_OFFSET) xor x"0001"
        );
        assert replica_records(transaction_count).fault_event_id =
               saved_fault_event_id
            report "Persistent B0 corruption changed its fault-event ID"
            severity failure;
        submit_transaction(
            x"6789", x"B006", NORMAL_PROFILE, '1',
            golden_result(x"6789", CAL_OFFSET)
        );

        submit_transaction(
            x"789A", x"B007",
            (
                enabled           => '1',
                fault_type        => SUPPRESS_FAULT_TYPE,
                data_xor_mask     => x"0000",
                sequence_xor_mask => x"0000",
                delay_cycles      => 0
            ),
            '0',
            (others => '0')
        );
        submit_transaction(
            x"89AB", x"B008", NORMAL_PROFILE, '1',
            golden_result(x"89AB", CAL_OFFSET)
        );

        submit_transaction(
            x"9ABC", x"B009",
            (
                enabled           => '1',
                fault_type        => STALE_FAULT_TYPE,
                data_xor_mask     => x"0000",
                sequence_xor_mask => x"0001",
                delay_cycles      => 0
            ),
            '0',
            (others => '0')
        );
        submit_transaction(
            x"ABCD", x"B00A", NORMAL_PROFILE, '1',
            golden_result(x"ABCD", CAL_OFFSET)
        );

        assert not active_fault and transaction_count = 11 and
               replica_count = transaction_count
            report "B0 suite ended with an active fault or incomplete records"
            severity failure;
        assert activation_count = 4 and restoration_count = 4
            report "B0 directed fault episodes were not activated/restored exactly once"
            severity failure;
        for transaction_index in 1 to transaction_count loop
            assert transactions(transaction_index).transaction_index =
                       transaction_index and
                   transactions(transaction_index).terminal_status =
                       TX_RESPONSE_HANDSHAKEN and
                   transactions(transaction_index).response_produced and
                   transactions(transaction_index).response_handshake
                report "B0 transaction ledger is incomplete"
                severity failure;
            assert replica_records(transaction_index).transaction_index =
                       transaction_index and
                   (replica_records(transaction_index).fault_event_id = 0 or
                    replica_records(transaction_index).fault_event_id <=
                        next_fault_event_id)
                report "B0 replica row is missing or has an invalid fault ID"
                severity failure;
        end loop;
        for event_index in 1 to event_count loop
            assert events(event_index).event_index = event_index and
                   events(event_index).observation_id = event_index
                report "B0 event or observation IDs are not strictly monotonic"
                severity failure;
            if events(event_index).event_kind = EVENT_REQUEST_ACCEPT then
                request_accept_event_count := request_accept_event_count + 1;
                assert events(event_index).fault_event_id = 0 and
                       events(event_index).transaction_index > 0
                    report "B0 REQUEST_ACCEPT has an invalid association"
                    severity failure;
            end if;
        end loop;
        assert request_accept_event_count = transaction_count
            report "B0 accepted-request and REQUEST_ACCEPT event counts differ"
            severity failure;
        emit_event(
            EVENT_RUN_END,
            cycle_count,
            0,
            now,
            EDGE_BETWEEN_EDGES,
            0,
            false,
            NORMAL_PROFILE,
            (others => '0')
        );

        if OUTPUT_DIRECTORY'length > 0 then
            file_open(
                transactions_open_status,
                transactions_file,
                OUTPUT_DIRECTORY & "/transactions.csv",
                write_mode
            );
            assert transactions_open_status = open_ok
                report "Unable to open B0 transactions.csv"
                severity failure;
            file_open(
                replica_open_status,
                replica_records_file,
                OUTPUT_DIRECTORY & "/replica_records.csv",
                write_mode
            );
            assert replica_open_status = open_ok
                report "Unable to open B0 replica_records.csv"
                severity failure;
            file_open(
                events_open_status,
                events_file,
                OUTPUT_DIRECTORY & "/events.csv",
                write_mode
            );
            assert events_open_status = open_ok
                report "Unable to open B0 events.csv"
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
                append_field(
                    output_line,
                    first_field,
                    "1"
                );
                append_field(
                    output_line,
                    first_field,
                    decimal_text(transaction_value.response_production_cycle)
                );
                append_field(
                    output_line,
                    first_field,
                    "1"
                );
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
                if transaction_value.result_valid_value = '1' then
                    append_field(output_line, first_field, "NOMINAL");
                else
                    append_field(output_line, first_field, "INVALID");
                end if;
                append_field(output_line, first_field, "NA");
                append_field(output_line, first_field, "NA");
                append_field(output_line, first_field, "NA");
                for unavailable_field in 1 to 11 loop
                    append_field(output_line, first_field, "NA");
                end loop;
                append_field(output_line, first_field, "0");
                append_field(output_line, first_field, "NA");
                append_field(
                    output_line,
                    first_field,
                    terminal_status_text(transaction_value.terminal_status)
                );
                writeline(transactions_file, output_line);
            end loop;

            for transaction_index in 1 to replica_count loop
                replica_value := replica_records(transaction_index);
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
                append_field(output_line, first_field, "R0");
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
                    decimal_text(replica_value.commanded_profile.delay_cycles)
                );
                append_field(output_line, first_field, bit_text(replica_value.raw_valid));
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
                        decimal_text(replica_value.adapted_valid_assert_cycle)
                    );
                else
                    append_field(output_line, first_field, "NA");
                end if;
                writeline(replica_records_file, output_line);
            end loop;

            for event_index in 1 to event_count loop
                event_value := events(event_index);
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
                if event_value.replica_is_r0 then
                    append_field(output_line, first_field, "R0");
                else
                    append_field(output_line, first_field, "NA");
                end if;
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
                for unavailable_field in 1 to 8 loop
                    append_field(output_line, first_field, "NA");
                end loop;
                append_field(output_line, first_field, "NA");
                writeline(events_file, output_line);
            end loop;

            file_close(transactions_file);
            file_close(replica_records_file);
            file_close(events_file);
        end if;

        report "B0 SINGLE-REPLICA DIRECTED TESTS PASSED"
            severity note;
        simulation_done <= '1';
        wait;
    end process stimulus;
end architecture test;
