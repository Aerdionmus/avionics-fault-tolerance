library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use std.textio.all;
use work.avft_types_pkg.all;

entity tb_avft_core is
    generic (
        CAL_OFFSET                   : natural range 0 to 65535 := 16;
        LANE_RESPONSE_TIMEOUT_CYCLES : positive := 2;
        MISMATCH_PERSISTENCE         : positive := 2;
        STANDBY_QUALIFY_SAMPLES      : positive := 3;
        OUTPUT_DIRECTORY             : string := "";
        RUN_ID                       : string := "";
        PROFILE_ID                   : string := "B3";
        SCENARIO_ID                  : string := "B3_DIRECTED_INTEGRATION_SUITE";
        SENSITIVITY_ONLY             : boolean := false
    );
end entity tb_avft_core;

architecture test of tb_avft_core is
    constant INSTRUMENTATION_MAX_TRANSACTIONS : positive := 2048;
    constant INSTRUMENTATION_MAX_EVENTS       : positive :=
        INSTRUMENTATION_MAX_TRANSACTIONS * 64;

    subtype replica_index_t is natural range 0 to 3;
    subtype optional_replica_index_t is integer range -1 to 3;
    type replica_index_array_t is array (replica_index_t) of natural;
    type replica_fault_id_array_t is array (replica_index_t) of natural;

    type fault_profile_t is record
        enabled            : std_logic;
        fault_type         : std_logic_vector(1 downto 0);
        data_xor_mask      : std_logic_vector(15 downto 0);
        sequence_xor_mask  : std_logic_vector(15 downto 0);
        delay_cycles       : natural range 0 to 255;
    end record fault_profile_t;

    constant NORMAL_FAULT_PROFILE : fault_profile_t := (
        enabled           => '0',
        fault_type        => "00",
        data_xor_mask     => (others => '0'),
        sequence_xor_mask => (others => '0'),
        delay_cycles      => 0
    );

    type fault_profile_array_t is array (replica_index_t) of fault_profile_t;

    type replica_sample_t is record
        valid       : std_logic;
        sequence_id : std_logic_vector(15 downto 0);
        data        : std_logic_vector(15 downto 0);
    end record replica_sample_t;

    type replica_sample_array_t is array (replica_index_t) of replica_sample_t;

    type fault_episode_state_t is record
        active  : boolean;
        event_id : natural;
        profile : fault_profile_t;
    end record fault_episode_state_t;

    constant EMPTY_FAULT_EPISODE : fault_episode_state_t := (
        active   => false,
        event_id => 0,
        profile  => NORMAL_FAULT_PROFILE
    );

    type fault_episode_array_t is array (replica_index_t) of fault_episode_state_t;

    type transaction_terminal_t is (
        TX_OPEN,
        TX_RESPONSE_HANDSHAKEN,
        TX_RESET_ABORTED_BEFORE_PRODUCTION,
        TX_RESET_ABORTED_AFTER_PRODUCTION,
        TX_PRODUCED_UNCONSUMED_AT_RUN_END,
        TX_NO_RESPONSE_AT_RUN_END
    );

    type transaction_record_t is record
        transaction_index       : natural;
        accepted_cycle          : natural;
        request_sequence_id     : std_logic_vector(15 downto 0);
        accepted_sample         : std_logic_vector(15 downto 0);
        golden_result_value     : std_logic_vector(15 downto 0);
        response_produced       : boolean;
        response_production_cycle : natural;
        response_production_observation_id : natural;
        response_handshake      : boolean;
        response_handshake_cycle : natural;
        response_handshake_observation_id : natural;
        response_sequence_id    : std_logic_vector(15 downto 0);
        result_valid_value      : std_logic;
        result_data_value       : std_logic_vector(15 downto 0);
        result_quality_value    : result_quality_t;
        diagnostic_event_value : std_logic;
        outlier_id_valid_value  : std_logic;
        outlier_id_value        : std_logic_vector(1 downto 0);
        close_observed          : boolean;
        post_close_captured     : boolean;
        close_cycle             : natural;
        pre_close_mode          : system_mode_t;
        post_close_mode         : system_mode_t;
        pre_close_active_mask   : std_logic_vector(3 downto 0);
        post_close_active_mask  : std_logic_vector(3 downto 0);
        pre_close_suspect_mask  : std_logic_vector(3 downto 0);
        post_close_suspect_mask : std_logic_vector(3 downto 0);
        pre_close_isolated_mask : std_logic_vector(3 downto 0);
        post_close_isolated_mask : std_logic_vector(3 downto 0);
        pre_close_standby_ready : std_logic;
        post_close_standby_ready : std_logic;
        reset_aborted           : boolean;
        reset_abort_cycle       : natural;
        terminal_status         : transaction_terminal_t;
    end record transaction_record_t;

    constant EMPTY_TRANSACTION_RECORD : transaction_record_t := (
        transaction_index        => 0,
        accepted_cycle           => 0,
        request_sequence_id      => (others => '0'),
        accepted_sample          => (others => '0'),
        golden_result_value      => (others => '0'),
        response_produced        => false,
        response_production_cycle => 0,
        response_production_observation_id => 0,
        response_handshake       => false,
        response_handshake_cycle => 0,
        response_handshake_observation_id => 0,
        response_sequence_id     => (others => '0'),
        result_valid_value       => '0',
        result_data_value        => (others => '0'),
        result_quality_value     => RESULT_QUALITY_NOMINAL,
        diagnostic_event_value  => '0',
        outlier_id_valid_value   => '0',
        outlier_id_value         => "00",
        close_observed           => false,
        post_close_captured      => false,
        close_cycle              => 0,
        pre_close_mode           => MODE_INITIALISING,
        post_close_mode          => MODE_INITIALISING,
        pre_close_active_mask    => (others => '0'),
        post_close_active_mask  => (others => '0'),
        pre_close_suspect_mask   => (others => '0'),
        post_close_suspect_mask  => (others => '0'),
        pre_close_isolated_mask  => (others => '0'),
        post_close_isolated_mask => (others => '0'),
        pre_close_standby_ready  => '0',
        post_close_standby_ready => '0',
        reset_aborted            => false,
        reset_abort_cycle        => 0,
        terminal_status          => TX_OPEN
    );

    type transaction_buffer_t is array (
        1 to INSTRUMENTATION_MAX_TRANSACTIONS
    ) of transaction_record_t;

    type replica_record_t is record
        transaction_index       : natural;
        request_sequence_id     : std_logic_vector(15 downto 0);
        replica_index           : replica_index_t;
        fault_event_id          : natural;
        commanded_profile       : fault_profile_t;
        raw_record              : replica_sample_t;
        adapted_record          : replica_sample_t;
        record_sample_cycle     : natural;
        adapted_valid_asserted  : boolean;
        adapted_valid_assert_cycle : natural;
    end record replica_record_t;

    constant EMPTY_REPLICA_RECORD : replica_record_t := (
        transaction_index          => 0,
        request_sequence_id        => (others => '0'),
        replica_index              => 0,
        fault_event_id             => 0,
        commanded_profile          => NORMAL_FAULT_PROFILE,
        raw_record                 => (valid => '0', sequence_id => (others => '0'), data => (others => '0')),
        adapted_record             => (valid => '0', sequence_id => (others => '0'), data => (others => '0')),
        record_sample_cycle        => 0,
        adapted_valid_asserted     => false,
        adapted_valid_assert_cycle => 0
    );

    type replica_record_matrix_t is array (
        1 to INSTRUMENTATION_MAX_TRANSACTIONS,
        replica_index_t
    ) of replica_record_t;

    type instrumentation_event_kind_t is (
        EVENT_RUN_START,
        EVENT_REQUEST_ACCEPT,
        EVENT_FAULT_ACTIVATION,
        EVENT_FAULT_RESTORATION,
        EVENT_FAULT_RESET_TERMINATION,
        EVENT_RESPONSE_PRODUCTION,
        EVENT_RESPONSE_HANDSHAKE,
        EVENT_DIAGNOSTIC,
        EVENT_OUTLIER_REPORTED,
        EVENT_ADAPTED_VALID_ASSERT,
        EVENT_ISOLATION_TRANSITION,
        EVENT_PROMOTION_TRANSITION,
        EVENT_MODE_TRANSITION,
        EVENT_RESET_ASSERTED,
        EVENT_RESET_DEASSERTED,
        EVENT_RESET_ABORT,
        EVENT_RUN_END
    );

    type instrumentation_edge_phase_t is (
        EDGE_PRE_FIRST_RISING,
        EDGE_PRE_RISING,
        EDGE_POST_RISING_SETTLED,
        EDGE_FALLING,
        EDGE_BETWEEN_EDGES
    );

    type instrumentation_event_t is record
        event_index          : natural;
        observation_id       : natural;
        fault_event_id       : natural;
        cycle_index          : natural;
        transaction_index    : natural;
        simulation_time      : time;
        edge_phase           : instrumentation_edge_phase_t;
        event_kind           : instrumentation_event_kind_t;
        replica_index        : optional_replica_index_t;
        fault_profile        : fault_profile_t;
        reported_outlier_id  : std_logic_vector(1 downto 0);
        response_sequence_id : std_logic_vector(15 downto 0);
        mode_before          : system_mode_t;
        mode_after           : system_mode_t;
        active_mask_before   : std_logic_vector(3 downto 0);
        active_mask_after    : std_logic_vector(3 downto 0);
        suspect_mask_before  : std_logic_vector(3 downto 0);
        suspect_mask_after   : std_logic_vector(3 downto 0);
        isolated_mask_before : std_logic_vector(3 downto 0);
        isolated_mask_after  : std_logic_vector(3 downto 0);
    end record instrumentation_event_t;

    constant EMPTY_INSTRUMENTATION_EVENT : instrumentation_event_t := (
        event_index          => 0,
        observation_id       => 0,
        fault_event_id       => 0,
        cycle_index          => 0,
        transaction_index    => 0,
        simulation_time      => 0 ns,
        edge_phase           => EDGE_BETWEEN_EDGES,
        event_kind           => EVENT_RUN_START,
        replica_index        => -1,
        fault_profile        => NORMAL_FAULT_PROFILE,
        reported_outlier_id  => "00",
        response_sequence_id => (others => '0'),
        mode_before          => MODE_INITIALISING,
        mode_after           => MODE_INITIALISING,
        active_mask_before   => (others => '0'),
        active_mask_after    => (others => '0'),
        suspect_mask_before  => (others => '0'),
        suspect_mask_after   => (others => '0'),
        isolated_mask_before => (others => '0'),
        isolated_mask_after  => (others => '0')
    );

    type event_buffer_t is array (
        1 to INSTRUMENTATION_MAX_EVENTS
    ) of instrumentation_event_t;

    type event_signature_t is record
        assigned          : boolean;
        cycle_index       : natural;
        transaction_index : natural;
        simulation_time   : time;
        edge_phase        : instrumentation_edge_phase_t;
        event_kind        : instrumentation_event_kind_t;
    end record event_signature_t;

    constant EMPTY_EVENT_SIGNATURE : event_signature_t := (
        assigned          => false,
        cycle_index       => 0,
        transaction_index => 0,
        simulation_time   => 0 ns,
        edge_phase        => EDGE_BETWEEN_EDGES,
        event_kind        => EVENT_RUN_START
    );

    type event_signature_buffer_t is array (
        1 to INSTRUMENTATION_MAX_EVENTS
    ) of event_signature_t;

    type fault_lifecycle_t is record
        replica_index             : replica_index_t;
        activation_count          : natural;
        termination_count         : natural;
        activation_profile        : fault_profile_t;
        activation_profile_loaded : boolean;
    end record fault_lifecycle_t;

    type fault_lifecycle_buffer_t is array (
        1 to INSTRUMENTATION_MAX_EVENTS
    ) of fault_lifecycle_t;

    signal instrumentation_settle_toggle : std_logic := '0';

    signal clk             : std_logic := '0';
    signal rst_n           : std_logic := '0';
    signal simulation_done : std_logic := '0';
    signal collision_test_clk : std_logic := '0';
    signal collision_test_rst_n : std_logic := '0';
    signal collision_test_case : natural range 0 to 3 := 0;
    signal collision_test_detected : std_logic_vector(2 downto 0) :=
        (others => '0');
    signal collision_test_falling_reset_seen : std_logic := '0';
    signal collision_test_unexpected : std_logic := '0';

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

    impure function commanded_profile(
        replica_index : replica_index_t
    ) return fault_profile_t is
    begin
        case replica_index is
            when 0 =>
                return (
                    enabled           => fault_enable_a,
                    fault_type        => fault_type_a,
                    data_xor_mask     => data_xor_mask_a,
                    sequence_xor_mask => sequence_xor_mask_a,
                    delay_cycles      => delay_cycles_a
                );
            when 1 =>
                return (
                    enabled           => fault_enable_b,
                    fault_type        => fault_type_b,
                    data_xor_mask     => data_xor_mask_b,
                    sequence_xor_mask => sequence_xor_mask_b,
                    delay_cycles      => delay_cycles_b
                );
            when 2 =>
                return (
                    enabled           => fault_enable_c,
                    fault_type        => fault_type_c,
                    data_xor_mask     => data_xor_mask_c,
                    sequence_xor_mask => sequence_xor_mask_c,
                    delay_cycles      => delay_cycles_c
                );
            when 3 =>
                return (
                    enabled           => fault_enable_d,
                    fault_type        => fault_type_d,
                    data_xor_mask     => data_xor_mask_d,
                    sequence_xor_mask => sequence_xor_mask_d,
                    delay_cycles      => delay_cycles_d
                );
        end case;
    end function commanded_profile;

    impure function raw_replica_sample(
        replica_index : replica_index_t
    ) return replica_sample_t is
    begin
        case replica_index is
            when 0 =>
                return (valid => raw_a_valid, sequence_id => raw_a_sequence_id, data => raw_a_data);
            when 1 =>
                return (valid => raw_b_valid, sequence_id => raw_b_sequence_id, data => raw_b_data);
            when 2 =>
                return (valid => raw_c_valid, sequence_id => raw_c_sequence_id, data => raw_c_data);
            when 3 =>
                return (valid => raw_d_valid, sequence_id => raw_d_sequence_id, data => raw_d_data);
        end case;
    end function raw_replica_sample;

    impure function adapted_replica_sample(
        replica_index : replica_index_t
    ) return replica_sample_t is
    begin
        case replica_index is
            when 0 =>
                return (valid => adapter_a_valid, sequence_id => adapter_a_sequence_id, data => adapter_a_data);
            when 1 =>
                return (valid => adapter_b_valid, sequence_id => adapter_b_sequence_id, data => adapter_b_data);
            when 2 =>
                return (valid => adapter_c_valid, sequence_id => adapter_c_sequence_id, data => adapter_c_data);
            when 3 =>
                return (valid => adapter_d_valid, sequence_id => adapter_d_sequence_id, data => adapter_d_data);
        end case;
    end function adapted_replica_sample;

    impure function adapter_valid_for_lane(
        replica_index : replica_index_t
    ) return std_logic is
    begin
        case replica_index is
            when 0 =>
                return adapter_a_valid;
            when 1 =>
                return adapter_b_valid;
            when 2 =>
                return adapter_c_valid;
            when 3 =>
                return adapter_d_valid;
        end case;
    end function adapter_valid_for_lane;

    function is_normal_profile(profile : fault_profile_t) return boolean is
    begin
        return profile.enabled = NORMAL_FAULT_PROFILE.enabled and
               profile.fault_type = NORMAL_FAULT_PROFILE.fault_type and
               profile.data_xor_mask = NORMAL_FAULT_PROFILE.data_xor_mask and
               profile.sequence_xor_mask = NORMAL_FAULT_PROFILE.sequence_xor_mask and
               profile.delay_cycles = NORMAL_FAULT_PROFILE.delay_cycles;
    end function is_normal_profile;

    function same_profile(
        left_profile  : fault_profile_t;
        right_profile : fault_profile_t
    ) return boolean is
    begin
        return left_profile.enabled = right_profile.enabled and
               left_profile.fault_type = right_profile.fault_type and
               left_profile.data_xor_mask = right_profile.data_xor_mask and
               left_profile.sequence_xor_mask = right_profile.sequence_xor_mask and
               left_profile.delay_cycles = right_profile.delay_cycles;
    end function same_profile;

    function reset_rising_edge_collision(
        reset_transition_now : boolean;
        rising_edge_now : boolean;
        reset_transition_seen : boolean;
        last_reset_transition_time : time;
        rising_edge_seen : boolean;
        last_rising_edge_time : time;
        sample_time : time
    ) return boolean is
    begin
        return (reset_transition_now and rising_edge_now) or
               (rising_edge_now and reset_transition_seen and
                last_reset_transition_time = sample_time) or
               (reset_transition_now and rising_edge_seen and
                last_rising_edge_time = sample_time);
    end function reset_rising_edge_collision;

    procedure initialize_event(
        variable event_value : out instrumentation_event_t;
        constant event_kind : in instrumentation_event_kind_t;
        constant cycle_index : in natural;
        constant transaction_index : in natural;
        constant event_time : in time;
        constant edge_phase : in instrumentation_edge_phase_t
    ) is
    begin
        event_value := EMPTY_INSTRUMENTATION_EVENT;
        event_value.event_kind := event_kind;
        event_value.cycle_index := cycle_index;
        event_value.transaction_index := transaction_index;
        event_value.simulation_time := event_time;
        event_value.edge_phase := edge_phase;
    end procedure initialize_event;

    procedure emit_observation(
        variable event_records : inout event_buffer_t;
        variable event_record_count : inout natural;
        variable next_event_index : inout natural;
        variable event_signatures : inout event_signature_buffer_t;
        variable observation_count : inout natural;
        variable created_observation_id : out natural;
        constant base_event : in instrumentation_event_t;
        constant associated_fault_ids : in replica_fault_id_array_t;
        constant force_na_fault_id : in boolean
    ) is
        variable observation_id : natural;
        variable event_row : instrumentation_event_t;
        variable have_association : boolean;
    begin
        assert observation_count < INSTRUMENTATION_MAX_EVENTS
            report "Instrumentation observation buffer capacity exceeded"
            severity failure;
        observation_count := observation_count + 1;
        observation_id := observation_count;
        created_observation_id := observation_id;

        event_signatures(observation_id).assigned := true;
        event_signatures(observation_id).cycle_index := base_event.cycle_index;
        event_signatures(observation_id).transaction_index := base_event.transaction_index;
        event_signatures(observation_id).simulation_time := base_event.simulation_time;
        event_signatures(observation_id).edge_phase := base_event.edge_phase;
        event_signatures(observation_id).event_kind := base_event.event_kind;

        have_association := false;
        if not force_na_fault_id then
            for replica_index in replica_index_t loop
                if associated_fault_ids(replica_index) /= 0 then
                    event_row := base_event;
                    event_row.observation_id := observation_id;
                    event_row.fault_event_id := associated_fault_ids(replica_index);
                    event_row.replica_index := replica_index;
                    assert event_signatures(observation_id).assigned and
                           event_row.cycle_index = event_signatures(observation_id).cycle_index and
                           event_row.transaction_index = event_signatures(observation_id).transaction_index and
                           event_row.simulation_time = event_signatures(observation_id).simulation_time and
                           event_row.edge_phase = event_signatures(observation_id).edge_phase and
                           event_row.event_kind = event_signatures(observation_id).event_kind
                        report "Instrumentation association changed its observation signature"
                        severity failure;
                    assert event_record_count < INSTRUMENTATION_MAX_EVENTS
                        report "Instrumentation event buffer capacity exceeded"
                        severity failure;
                    event_record_count := event_record_count + 1;
                    next_event_index := next_event_index + 1;
                    event_row.event_index := next_event_index;
                    event_records(event_record_count) := event_row;
                    have_association := true;
                end if;
            end loop;
        end if;

        if force_na_fault_id or not have_association then
            event_row := base_event;
            event_row.observation_id := observation_id;
            event_row.fault_event_id := 0;
            assert event_record_count < INSTRUMENTATION_MAX_EVENTS
                report "Instrumentation event buffer capacity exceeded"
                severity failure;
            event_record_count := event_record_count + 1;
            next_event_index := next_event_index + 1;
            event_row.event_index := next_event_index;
            event_records(event_record_count) := event_row;
        end if;
    end procedure emit_observation;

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
        variable padding_count  : natural;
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
                remaining_value := character'pos(digits(digit_index));
                digits(digit_index) :=
                    digits(digit_count - digit_index + 1);
                digits(digit_count - digit_index + 1) :=
                    character'val(remaining_value);
            end loop;
        end if;

        for prefix_index in prefix_value'range loop
            result_value(output_position) := prefix_value(prefix_index);
            output_position := output_position + 1;
        end loop;
        if digit_count < 6 then
            padding_count := 6 - digit_count;
            for padding_index in 1 to padding_count loop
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
        variable escaped_value : string(1 to (2 * value'length) + 2);
        variable output_index  : natural := 1;
    begin
        escaped_value(output_index) := '"';
        output_index := output_index + 1;
        for character_index in value'range loop
            if value(character_index) = '"' then
                escaped_value(output_index) := '"';
                output_index := output_index + 1;
            end if;
            escaped_value(output_index) := value(character_index);
            output_index := output_index + 1;
        end loop;
        escaped_value(output_index) := '"';
        return escaped_value(1 to output_index);
    end function csv_quoted;

    procedure append_csv_field(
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
    end procedure append_csv_field;

    function bit_text(value : std_logic) return string is
    begin
        case value is
            when '0' =>
                return "0";
            when '1' =>
                return "1";
            when others =>
                assert false
                    report "CSV boolean contains a non-binary std_logic value"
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

    function binary_text(
        value : std_logic_vector;
        allow_uninitialized : boolean := false
    ) return string is
        variable result_value : string(1 to value'length);
        variable output_index : natural := 1;
        variable all_uninitialized : boolean := true;
    begin
        for bit_index in value'range loop
            if value(bit_index) /= 'U' then
                all_uninitialized := false;
            end if;
        end loop;
        if allow_uninitialized and all_uninitialized then
            return "NA";
        end if;

        for bit_index in value'range loop
            case value(bit_index) is
                when '0' =>
                    result_value(output_index) := '0';
                when '1' =>
                    result_value(output_index) := '1';
                when others =>
                    assert false
                        report "CSV binary field contains a non-binary std_logic value"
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
                assert false
                    report "CSV hexadecimal field contains a non-binary value"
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

    function mode_text(
        value : system_mode_t;
        allow_uninitialized : boolean := false
    ) return string is
    begin
        case value is
            when MODE_INITIALISING      => return "INITIALISING";
            when MODE_TRIPLEX_NOMINAL   => return "TRIPLEX_NOMINAL";
            when MODE_TRIPLEX_SUSPECT   => return "TRIPLEX_SUSPECT";
            when MODE_DEGRADED_DUPLEX   => return "DEGRADED_DUPLEX";
            when MODE_SPARE_QUALIFYING  => return "SPARE_QUALIFYING";
            when MODE_TRIPLEX_RECOVERED => return "TRIPLEX_RECOVERED";
            when "UUUU" =>
                if allow_uninitialized then
                    return "NA";
                end if;
                assert false
                    report "Uninitialized system mode cannot be serialized"
                    severity failure;
                return "NA";
            when others =>
                assert false
                    report "Unknown system mode in CSV record: " &
                           std_logic'image(value(3)) &
                           std_logic'image(value(2)) &
                           std_logic'image(value(1)) &
                           std_logic'image(value(0))
                    severity failure;
                return "NA";
        end case;
    end function mode_text;

    function quality_text(value : result_quality_t) return string is
    begin
        case value is
            when RESULT_QUALITY_NOMINAL  => return "NOMINAL";
            when RESULT_QUALITY_DEGRADED => return "DEGRADED";
            when RESULT_QUALITY_INVALID  => return "INVALID";
            when RESULT_QUALITY_RESERVED => return "RESERVED";
            when others =>
                assert false report "Unknown result quality in CSV record"
                    severity failure;
                return "NA";
        end case;
    end function quality_text;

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
                assert false report "Open transaction cannot be serialized"
                    severity failure;
                return "NA";
        end case;
    end function terminal_status_text;

    function edge_phase_text(value : instrumentation_edge_phase_t) return string is
    begin
        case value is
            when EDGE_PRE_FIRST_RISING => return "PRE_FIRST_RISING";
            when EDGE_PRE_RISING => return "PRE_RISING";
            when EDGE_POST_RISING_SETTLED => return "POST_RISING_SETTLED";
            when EDGE_FALLING => return "FALLING";
            when EDGE_BETWEEN_EDGES => return "BETWEEN_EDGES";
        end case;
    end function edge_phase_text;

    function event_type_text(value : instrumentation_event_kind_t) return string is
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
            when EVENT_DIAGNOSTIC => return "DIAGNOSTIC_EVENT";
            when EVENT_OUTLIER_REPORTED => return "OUTLIER_REPORTED";
            when EVENT_ADAPTED_VALID_ASSERT => return "ADAPTED_VALID_ASSERT";
            when EVENT_ISOLATION_TRANSITION => return "ISOLATION_TRANSITION";
            when EVENT_PROMOTION_TRANSITION => return "PROMOTION_TRANSITION";
            when EVENT_MODE_TRANSITION => return "MODE_TRANSITION";
            when EVENT_RESET_ASSERTED => return "RESET_ASSERTED";
            when EVENT_RESET_DEASSERTED => return "RESET_DEASSERTED";
            when EVENT_RESET_ABORT => return "RESET_ABORT";
            when EVENT_RUN_END => return "RUN_END";
        end case;
    end function event_type_text;

    function replica_text(value : optional_replica_index_t) return string is
    begin
        case value is
            when -1 => return "NA";
            when 0 => return "A";
            when 1 => return "B";
            when 2 => return "C";
            when 3 => return "D";
        end case;
    end function replica_text;

    function command_fault_type_text(value : std_logic_vector(1 downto 0))
        return string is
    begin
        case value is
            when "00" => return "NONE";
            when "01" => return "DATA_CORRUPTION";
            when "10" => return "VALID_SUPPRESSION";
            when "11" => return "STALE_SEQUENCE";
            when others =>
                assert false report "Unknown adapter fault type in CSV record"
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
                assert false report "Unknown logical fault type in CSV record"
                    severity failure;
                return "NA";
        end case;
    end function logical_fault_type_text;

    function event_has_state_snapshot(value : instrumentation_event_kind_t)
        return boolean is
    begin
        return value = EVENT_ISOLATION_TRANSITION or
               value = EVENT_PROMOTION_TRANSITION or
               value = EVENT_MODE_TRANSITION or
               value = EVENT_RESET_ASSERTED or
               value = EVENT_RESET_DEASSERTED;
    end function event_has_state_snapshot;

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
        signal delay_cycles_c_signal : inout natural range 0 to 255;
        d_suppressed : in boolean := false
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
               delay_cycles_a = 0
            report scenario_name & ": A or D was not configured normally"
            severity error;
        if d_suppressed then
            assert fault_enable_d = '1' and fault_type_d = "10" and
                   data_xor_mask_d = x"0000" and
                   sequence_xor_mask_d = x"0000" and delay_cycles_d = 0
                report scenario_name & ": D suppression was not retained"
                severity error;
        else
            assert fault_enable_d = '0' and fault_type_d = "00" and
                   data_xor_mask_d = x"0000" and
                   sequence_xor_mask_d = x"0000" and delay_cycles_d = 0
                report scenario_name & ": D was not configured normally"
                severity error;
        end if;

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
               adapter_a_sequence_id = sequence_value and
               adapter_b_sequence_id = sequence_value and
               adapter_c_sequence_id = sequence_value
            report scenario_name & ": A/B/C records were not valid for the request before close"
            severity error;
        assert adapter_a_data = expected_data
            report scenario_name & ": normal A did not provide the golden result"
            severity error;
        if d_suppressed then
            assert adapter_d_valid = '0'
                report scenario_name & ": D suppression did not block qualification"
                severity error;
        else
            assert adapter_d_valid = '1' and
                   adapter_d_sequence_id = sequence_value and
                   adapter_d_data = expected_data
                report scenario_name & ": normal standby D did not provide the golden result"
                severity error;
        end if;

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

    reset_rising_edge_collision_guard : process(clk, rst_n)
        variable reset_transition_seen : boolean := false;
        variable last_reset_transition_time : time := 0 ns;
        variable rising_edge_seen : boolean := false;
        variable last_rising_edge_time : time := 0 ns;
    begin
        if clk'event or rst_n'event then
            assert not reset_rising_edge_collision(
                rst_n'event,
                clk'event and rising_edge(clk),
                reset_transition_seen,
                last_reset_transition_time,
                rising_edge_seen,
                last_rising_edge_time,
                now
            )
                report "Reset must not transition on a rising clock edge"
                severity failure;

            if rst_n'event then
                reset_transition_seen := true;
                last_reset_transition_time := now;
            end if;
            if clk'event and rising_edge(clk) then
                rising_edge_seen := true;
                last_rising_edge_time := now;
            end if;
        end if;
    end process reset_rising_edge_collision_guard;

    reset_rising_edge_collision_self_check : process(
        collision_test_clk,
        collision_test_rst_n
    )
        variable reset_transition_seen : boolean := false;
        variable last_reset_transition_time : time := 0 ns;
        variable rising_edge_seen : boolean := false;
        variable last_rising_edge_time : time := 0 ns;
    begin
        if collision_test_clk'event or collision_test_rst_n'event then
            if reset_rising_edge_collision(
                collision_test_rst_n'event,
                collision_test_clk'event and rising_edge(collision_test_clk),
                reset_transition_seen,
                last_reset_transition_time,
                rising_edge_seen,
                last_rising_edge_time,
                now
            ) then
                case collision_test_case is
                    when 0 =>
                        collision_test_detected(0) <= '1';
                    when 1 =>
                        collision_test_detected(1) <= '1';
                    when 2 =>
                        collision_test_detected(2) <= '1';
                    when others =>
                        collision_test_unexpected <= '1';
                end case;
            end if;

            if collision_test_clk'event and
               falling_edge(collision_test_clk) and
               collision_test_rst_n'event then
                collision_test_falling_reset_seen <= '1';
            end if;

            if collision_test_rst_n'event then
                reset_transition_seen := true;
                last_reset_transition_time := now;
            end if;
            if collision_test_clk'event and
               rising_edge(collision_test_clk) then
                rising_edge_seen := true;
                last_rising_edge_time := now;
            end if;
        end if;
    end process reset_rising_edge_collision_self_check;

    reset_rising_edge_collision_test_stimulus : process
    begin
        wait for 10 ns;
        collision_test_clk <= '1';
        collision_test_rst_n <= '1';

        wait for 5 ns;
        collision_test_clk <= '0';
        collision_test_rst_n <= '0';

        wait for 5 ns;
        collision_test_case <= 1;
        collision_test_clk <= '1';
        wait for 0 ns;
        collision_test_rst_n <= '1';

        wait for 5 ns;
        collision_test_case <= 3;
        collision_test_clk <= '0';
        collision_test_rst_n <= '0';

        wait for 5 ns;
        collision_test_case <= 2;
        collision_test_rst_n <= '1';
        wait for 0 ns;
        collision_test_clk <= '1';

        wait for 5 ns;
        assert collision_test_detected = "111"
            report "Reset collision self-check missed a required event ordering"
            severity failure;
        assert collision_test_falling_reset_seen = '1' and
               collision_test_unexpected = '0'
            report "A legal falling-edge reset was rejected"
            severity failure;
        wait;
    end process reset_rising_edge_collision_test_stimulus;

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

    instrumentation_settle : process
    begin
        loop
            wait until rising_edge(clk);
            wait for 1 ns;
            instrumentation_settle_toggle <= not instrumentation_settle_toggle;
        end loop;
    end process instrumentation_settle;

    instrumentation_monitor : process
        file transactions_output : text;
        file replica_records_output : text;
        file events_output : text;
        variable cycle_counter                 : natural := 0;
        variable cycle_started                 : boolean := false;
        variable previous_cycle                : natural := 0;
        variable accepted_transaction_count    : natural := 0;
        variable edge_transaction_index        : natural := 0;
        variable transaction_record_count      : natural := 0;
        variable replica_record_count          : natural := 0;
        variable event_record_count            : natural := 0;
        variable next_event_index              : natural := 0;
        variable observation_count             : natural := 0;
        variable next_fault_event_id           : natural := 0;
        variable request_accept_event_count    : natural := 0;
        variable transactions                  : transaction_buffer_t;
        variable replica_records               : replica_record_matrix_t;
        variable event_records                 : event_buffer_t;
        variable event_signatures              : event_signature_buffer_t;
        variable fault_lifecycle               : fault_lifecycle_buffer_t;
        variable fault_episodes                : fault_episode_array_t :=
            (others => EMPTY_FAULT_EPISODE);
        variable transaction_fault_ids         : replica_fault_id_array_t :=
            (others => 0);
        variable isolation_cause_fault_ids     : replica_fault_id_array_t :=
            (others => 0);
        variable accepted_profiles             : fault_profile_array_t :=
            (others => NORMAL_FAULT_PROFILE);
        variable late_adapter_pending          : std_logic_vector(3 downto 0) :=
            (others => '0');
        variable late_transaction_slot         : natural := 0;
        variable late_transaction_index        : natural := 0;
        variable late_transaction_sequence_id  : std_logic_vector(15 downto 0) :=
            (others => '0');
        variable late_transaction_fault_ids   : replica_fault_id_array_t :=
            (others => 0);
        variable late_transaction_profiles    : fault_profile_array_t :=
            (others => NORMAL_FAULT_PROFILE);
        variable current_transaction           : transaction_record_t :=
            EMPTY_TRANSACTION_RECORD;
        variable current_transaction_open      : boolean := false;
        variable current_transaction_slot      : natural := 0;
        variable replica_rows_captured         : boolean := false;
        variable post_edge_pending             : boolean := false;
        variable post_edge_cycle               : natural := 0;
        variable close_post_pending            : boolean := false;
        variable pre_edge_mode                 : system_mode_t := MODE_INITIALISING;
        variable pre_edge_active_mask          : std_logic_vector(3 downto 0) :=
            (others => '0');
        variable pre_edge_suspect_mask         : std_logic_vector(3 downto 0) :=
            (others => '0');
        variable pre_edge_isolated_mask        : std_logic_vector(3 downto 0) :=
            (others => '0');
        variable pre_edge_standby_ready        : std_logic := '0';
        variable edge_profiles                : fault_profile_array_t :=
            (others => NORMAL_FAULT_PROFILE);
        variable observed_fault_ids            : replica_fault_id_array_t :=
            (others => 0);
        variable transition_fault_ids          : replica_fault_id_array_t :=
            (others => 0);
        variable working_event                 : instrumentation_event_t :=
            EMPTY_INSTRUMENTATION_EVENT;
        variable working_event_ids             : replica_fault_id_array_t :=
            (others => 0);
        variable created_observation_id        : natural := 0;
        variable lane_fault_id                : natural := 0;
        variable reset_event_cycle             : natural := 0;
        variable reset_event_transaction_index : natural := 0;
        variable pending_reset_cycle            : natural := 0;
        variable pending_reset_time             : time := 0 ns;
        variable pending_reset_phase            : instrumentation_edge_phase_t :=
            EDGE_BETWEEN_EDGES;
        variable pending_reset_fault_ids        : replica_fault_id_array_t :=
            (others => 0);
        variable pending_reset_fault_profiles   : fault_profile_array_t :=
            (others => NORMAL_FAULT_PROFILE);
        variable pending_reset_transaction_ids  : replica_fault_id_array_t :=
            (others => 0);
        variable pending_reset_termination      : boolean := false;
        variable pending_reset_abort            : boolean := false;
        variable pending_reset_transaction_index : natural := 0;
        variable post_edge_state_last_event_index : natural := 0;
        variable state_event_rows_start         : natural := 0;
        variable state_event_rank               : natural := 0;
        variable previous_state_event_rank      : natural := 0;
        variable event_phase                   : instrumentation_edge_phase_t :=
            EDGE_BETWEEN_EDGES;
        variable last_falling_time             : time := 0 ns;
        variable last_rising_time              : time := 0 ns;
        variable falling_edge_seen             : boolean := false;
        variable rising_edge_seen              : boolean := false;
        variable monitor_finished              : boolean := false;
        variable any_event_fault               : boolean := false;
        variable transactions_open_status      : file_open_status;
        variable replica_records_open_status   : file_open_status;
        variable events_open_status            : file_open_status;
        variable output_line                   : line;
        variable first_output_field            : boolean := true;
        variable output_transaction            : transaction_record_t;
        variable output_replica                : replica_record_t;
        variable output_event                  : instrumentation_event_t;
        variable output_fault_profile          : fault_profile_t;
    begin
        assert OUTPUT_DIRECTORY'length = 0 or
               (RUN_ID'length > 0 and PROFILE_ID'length > 0 and
                SCENARIO_ID'length > 0)
            report "CSV output requires non-empty run, profile, and scenario IDs"
            severity failure;

        initialize_event(
            working_event,
            EVENT_RUN_START,
            0,
            0,
            now,
            EDGE_PRE_FIRST_RISING
        );
        emit_observation(
            event_records,
            event_record_count,
            next_event_index,
            event_signatures,
            observation_count,
            created_observation_id,
            working_event,
            working_event_ids,
            true
        );

        while not monitor_finished loop
            wait on clk, rst_n, instrumentation_settle_toggle, simulation_done;

            if clk'event and falling_edge(clk) then
                last_falling_time := now;
                falling_edge_seen := true;
            end if;

            if rst_n'event then
                if clk'event and rising_edge(clk) then
                    if cycle_started then
                        reset_event_cycle := cycle_counter + 1;
                        event_phase := EDGE_PRE_RISING;
                    else
                        reset_event_cycle := 0;
                        event_phase := EDGE_PRE_FIRST_RISING;
                    end if;
                elsif clk'event and falling_edge(clk) then
                    reset_event_cycle := cycle_counter;
                    event_phase := EDGE_FALLING;
                elsif falling_edge_seen and now = last_falling_time then
                    reset_event_cycle := cycle_counter;
                    event_phase := EDGE_FALLING;
                else
                    reset_event_cycle := cycle_counter;
                    event_phase := EDGE_BETWEEN_EDGES;
                end if;

                assert not (rising_edge_seen and now = last_rising_time)
                    report "Reset must not change in the same simulation time as a rising edge"
                    severity failure;

                working_event_ids := (others => 0);
                for replica_index in replica_index_t loop
                    if fault_episodes(replica_index).active then
                        working_event_ids(replica_index) :=
                            fault_episodes(replica_index).event_id;
                    end if;
                end loop;

                if rst_n = '0' then
                    reset_event_transaction_index := 0;
                    if current_transaction_open then
                        reset_event_transaction_index :=
                            current_transaction.transaction_index;
                    end if;
                    initialize_event(
                        working_event,
                        EVENT_RESET_ASSERTED,
                        reset_event_cycle,
                        reset_event_transaction_index,
                        now,
                        event_phase
                    );
                else
                    initialize_event(
                        working_event,
                        EVENT_RESET_DEASSERTED,
                        reset_event_cycle,
                        0,
                        now,
                        event_phase
                    );
                end if;
                working_event.mode_before := system_mode;
                working_event.mode_after := system_mode;
                working_event.active_mask_before := active_replica_mask;
                working_event.active_mask_after := active_replica_mask;
                working_event.suspect_mask_before := suspect_replica_mask;
                working_event.suspect_mask_after := suspect_replica_mask;
                working_event.isolated_mask_before := isolated_replica_mask;
                working_event.isolated_mask_after := isolated_replica_mask;
                emit_observation(
                    event_records,
                    event_record_count,
                    next_event_index,
                    event_signatures,
                    observation_count,
                    created_observation_id,
                    working_event,
                    working_event_ids,
                    false
                );
            end if;

            if clk'event and rising_edge(clk) then
                if cycle_started then
                    previous_cycle := cycle_counter;
                    cycle_counter := cycle_counter + 1;
                    assert cycle_counter = previous_cycle + 1
                        report "Instrumentation cycle counter is not monotonic"
                        severity failure;
                else
                    cycle_counter := 0;
                    previous_cycle := 0;
                    cycle_started := true;
                end if;
                last_rising_time := now;
                rising_edge_seen := true;
                post_edge_pending := true;
                post_edge_cycle := cycle_counter;
                close_post_pending := false;

                pre_edge_mode := system_mode;
                pre_edge_active_mask := active_replica_mask;
                pre_edge_suspect_mask := suspect_replica_mask;
                pre_edge_isolated_mask := isolated_replica_mask;
                pre_edge_standby_ready := standby_ready;
                edge_transaction_index := 0;
                if current_transaction_open then
                    edge_transaction_index :=
                        current_transaction.transaction_index;
                end if;
                assert not pending_reset_termination and not pending_reset_abort
                    report "A pending reset record was not emitted before the next rising edge"
                    severity failure;
                pending_reset_termination := false;
                pending_reset_abort := false;
                pending_reset_fault_ids := (others => 0);
                pending_reset_fault_profiles :=
                    (others => NORMAL_FAULT_PROFILE);
                pending_reset_transaction_ids := (others => 0);
                pending_reset_transaction_index := 0;

                if rst_n = '1' then
                    if request_accept = '1' then
                        assert sample_valid = '1' and sample_ready = '1'
                            report "request_accept disagrees with pre-edge request inputs"
                            severity failure;
                        assert not current_transaction_open
                            report "A second request was accepted while one was outstanding"
                            severity failure;
                        assert accepted_transaction_count <
                               INSTRUMENTATION_MAX_TRANSACTIONS
                            report "Instrumentation transaction buffer capacity exceeded"
                            severity failure;
                        assert replica_record_count + 4 <=
                               INSTRUMENTATION_MAX_TRANSACTIONS * 4
                            report "Instrumentation replica buffer capacity exceeded"
                            severity failure;

                        accepted_transaction_count :=
                            accepted_transaction_count + 1;
                        transaction_record_count :=
                            transaction_record_count + 1;
                        assert accepted_transaction_count =
                               transaction_record_count
                            report "Accepted request did not create exactly one transaction record"
                            severity failure;
                        current_transaction := EMPTY_TRANSACTION_RECORD;
                        current_transaction.transaction_index :=
                            accepted_transaction_count;
                        current_transaction.accepted_cycle := cycle_counter;
                        current_transaction.request_sequence_id := sample_sequence_id;
                        current_transaction.accepted_sample := sample_data;
                        current_transaction.golden_result_value :=
                            golden_result(sample_data, CAL_OFFSET);
                        current_transaction.terminal_status := TX_OPEN;
                        current_transaction_slot := accepted_transaction_count;
                        transactions(current_transaction_slot) :=
                            current_transaction;
                        current_transaction_open := true;
                        edge_transaction_index :=
                            current_transaction.transaction_index;
                        replica_rows_captured := false;
                        transaction_fault_ids := (others => 0);
                        accepted_profiles := (others => NORMAL_FAULT_PROFILE);

                        initialize_event(
                            working_event,
                            EVENT_REQUEST_ACCEPT,
                            cycle_counter,
                            accepted_transaction_count,
                            now,
                            EDGE_PRE_RISING
                        );
                        assert working_event.response_sequence_id = x"0000"
                            report "REQUEST_ACCEPT must not carry a response sequence ID"
                            severity failure;
                        working_event_ids := (others => 0);
                        emit_observation(
                            event_records,
                            event_record_count,
                            next_event_index,
                            event_signatures,
                            observation_count,
                            created_observation_id,
                            working_event,
                            working_event_ids,
                            true
                        );
                        request_accept_event_count :=
                            request_accept_event_count + 1;

                        for replica_index in replica_index_t loop
                            edge_profiles(replica_index) :=
                                commanded_profile(replica_index);

                            if fault_episodes(replica_index).active then
                                if is_normal_profile(edge_profiles(replica_index)) then
                                    lane_fault_id :=
                                        fault_episodes(replica_index).event_id;
                                    assert lane_fault_id > 0 and
                                           fault_lifecycle(lane_fault_id).replica_index =
                                               replica_index and
                                           fault_lifecycle(lane_fault_id).activation_count = 1 and
                                           fault_lifecycle(lane_fault_id).termination_count = 0
                                        report "Invalid fault-event restoration lifecycle"
                                        severity failure;

                                    working_event_ids := (others => 0);
                                    working_event_ids(replica_index) :=
                                        lane_fault_id;
                                    initialize_event(
                                        working_event,
                                        EVENT_FAULT_RESTORATION,
                                        cycle_counter,
                                        accepted_transaction_count,
                                        now,
                                        EDGE_PRE_RISING
                                    );
                                    working_event.replica_index := replica_index;
                                    working_event.fault_profile :=
                                        edge_profiles(replica_index);
                                    emit_observation(
                                        event_records,
                                        event_record_count,
                                        next_event_index,
                                        event_signatures,
                                        observation_count,
                                        created_observation_id,
                                        working_event,
                                        working_event_ids,
                                        false
                                    );
                                    fault_lifecycle(lane_fault_id).termination_count := 1;
                                    fault_episodes(replica_index) :=
                                        EMPTY_FAULT_EPISODE;
                                else
                                    assert same_profile(
                                        edge_profiles(replica_index),
                                        fault_episodes(replica_index).profile
                                    )
                                        report "Fault profile changed without normal-profile restoration"
                                        severity failure;
                                    transaction_fault_ids(replica_index) :=
                                        fault_episodes(replica_index).event_id;
                                end if;
                            elsif not is_normal_profile(edge_profiles(replica_index)) then
                                assert next_fault_event_id <
                                       INSTRUMENTATION_MAX_EVENTS
                                    report "Instrumentation fault-event ID capacity exceeded"
                                    severity failure;
                                next_fault_event_id := next_fault_event_id + 1;
                                lane_fault_id := next_fault_event_id;
                                fault_lifecycle(lane_fault_id).replica_index :=
                                    replica_index;
                                fault_lifecycle(lane_fault_id).activation_count := 1;
                                fault_lifecycle(lane_fault_id).termination_count := 0;
                                fault_lifecycle(lane_fault_id).activation_profile_loaded :=
                                    false;
                                fault_episodes(replica_index).active := true;
                                fault_episodes(replica_index).event_id := lane_fault_id;
                                fault_episodes(replica_index).profile :=
                                    edge_profiles(replica_index);
                                transaction_fault_ids(replica_index) := lane_fault_id;

                                working_event_ids := (others => 0);
                                working_event_ids(replica_index) := lane_fault_id;
                                initialize_event(
                                    working_event,
                                    EVENT_FAULT_ACTIVATION,
                                    cycle_counter,
                                    accepted_transaction_count,
                                    now,
                                    EDGE_PRE_RISING
                                );
                                working_event.replica_index := replica_index;
                                working_event.fault_profile :=
                                    edge_profiles(replica_index);
                                emit_observation(
                                    event_records,
                                    event_record_count,
                                    next_event_index,
                                    event_signatures,
                                    observation_count,
                                    created_observation_id,
                                    working_event,
                                    working_event_ids,
                                    false
                                );
                            end if;

                            accepted_profiles(replica_index) :=
                                edge_profiles(replica_index);
                        end loop;
                    end if;

                    if response_valid = '1' and response_ready = '1' then
                        assert current_transaction_open
                            report "Response handshake occurred without an outstanding request"
                            severity failure;
                        assert current_transaction.response_produced
                            report "Response handshake occurred before response production"
                            severity failure;
                        assert not current_transaction.response_handshake
                            report "Duplicate response handshake observed"
                            severity failure;

                        initialize_event(
                            working_event,
                            EVENT_RESPONSE_HANDSHAKE,
                            cycle_counter,
                            current_transaction.transaction_index,
                            now,
                            EDGE_PRE_RISING
                        );
                        working_event.response_sequence_id :=
                            current_transaction.response_sequence_id;
                        emit_observation(
                            event_records,
                            event_record_count,
                            next_event_index,
                            event_signatures,
                            observation_count,
                            created_observation_id,
                            working_event,
                            transaction_fault_ids,
                            false
                        );

                        current_transaction.response_handshake := true;
                        current_transaction.response_handshake_cycle :=
                            cycle_counter;
                        current_transaction.response_handshake_observation_id :=
                            created_observation_id;
                        current_transaction.terminal_status :=
                            TX_RESPONSE_HANDSHAKEN;
                        transactions(current_transaction_slot) :=
                            current_transaction;
                        late_adapter_pending := (others => '0');
                        for replica_index in replica_index_t loop
                            if accepted_profiles(replica_index).delay_cycles > 0 and
                               not replica_records(
                                   current_transaction_slot,
                                   replica_index
                               ).adapted_valid_asserted then
                                late_adapter_pending(replica_index) := '1';
                            end if;
                        end loop;
                        if late_adapter_pending /= "0000" then
                            late_transaction_slot := current_transaction_slot;
                            late_transaction_index :=
                                current_transaction.transaction_index;
                            late_transaction_sequence_id :=
                                current_transaction.request_sequence_id;
                            late_transaction_fault_ids := transaction_fault_ids;
                            late_transaction_profiles := accepted_profiles;
                        end if;
                        current_transaction_open := false;
                    end if;

                    if current_transaction_open and
                       cycle_counter = current_transaction.accepted_cycle +
                           LANE_RESPONSE_TIMEOUT_CYCLES then
                        assert not current_transaction.close_observed
                            report "Transaction close edge was observed more than once"
                            severity failure;
                        current_transaction.close_observed := true;
                        current_transaction.close_cycle := cycle_counter;
                        current_transaction.pre_close_mode := system_mode;
                        current_transaction.pre_close_active_mask :=
                            active_replica_mask;
                        current_transaction.pre_close_suspect_mask :=
                            suspect_replica_mask;
                        current_transaction.pre_close_isolated_mask :=
                            isolated_replica_mask;
                        current_transaction.pre_close_standby_ready :=
                            standby_ready;
                        close_post_pending := true;
                    end if;
                else
                    pending_reset_cycle := cycle_counter;
                    late_adapter_pending := (others => '0');
                    pending_reset_time := now;
                    pending_reset_phase := EDGE_PRE_RISING;
                    for replica_index in replica_index_t loop
                        if fault_episodes(replica_index).active then
                            lane_fault_id :=
                                fault_episodes(replica_index).event_id;
                            assert lane_fault_id > 0 and
                                   fault_lifecycle(lane_fault_id).replica_index =
                                       replica_index and
                                   fault_lifecycle(lane_fault_id).activation_count = 1 and
                                   fault_lifecycle(lane_fault_id).termination_count = 0
                                report "Invalid fault-event reset-termination lifecycle"
                                severity failure;

                            pending_reset_fault_ids(replica_index) :=
                                lane_fault_id;
                            pending_reset_fault_profiles(replica_index) :=
                                fault_episodes(replica_index).profile;
                            pending_reset_termination := true;
                        end if;
                    end loop;

                    if current_transaction_open then
                        pending_reset_abort := true;
                        pending_reset_transaction_index :=
                            current_transaction.transaction_index;
                        pending_reset_transaction_ids :=
                            transaction_fault_ids;
                        current_transaction.reset_aborted := true;
                        current_transaction.reset_abort_cycle := cycle_counter;
                        if current_transaction.response_produced then
                            current_transaction.terminal_status :=
                                TX_RESET_ABORTED_AFTER_PRODUCTION;
                        else
                            current_transaction.terminal_status :=
                                TX_RESET_ABORTED_BEFORE_PRODUCTION;
                        end if;
                        transactions(current_transaction_slot) :=
                            current_transaction;
                        current_transaction_open := false;
                    end if;
                end if;
            end if;

            if instrumentation_settle_toggle'event then
                assert post_edge_pending and post_edge_cycle = cycle_counter
                    report "Settled sample did not match a preceding rising edge"
                    severity failure;

                if close_post_pending then
                    assert current_transaction.close_observed and
                           current_transaction.close_cycle = post_edge_cycle
                        report "Post-close state has no matching pre-close capture"
                        severity failure;
                    current_transaction.post_close_mode := system_mode;
                    current_transaction.post_close_active_mask :=
                        active_replica_mask;
                    current_transaction.post_close_suspect_mask :=
                        suspect_replica_mask;
                    current_transaction.post_close_isolated_mask :=
                        isolated_replica_mask;
                    current_transaction.post_close_standby_ready :=
                        standby_ready;
                    current_transaction.post_close_captured := true;
                    transactions(current_transaction_slot) :=
                        current_transaction;
                    close_post_pending := false;
                end if;

                if current_transaction_open then
                    if not replica_rows_captured and
                       current_transaction.accepted_cycle = post_edge_cycle then
                        assert captured_sample_data =
                                   current_transaction.accepted_sample and
                               captured_sequence_id =
                                   current_transaction.request_sequence_id
                            report "Accepted request did not settle into captured request outputs"
                            severity failure;
                        for replica_index in replica_index_t loop
                            replica_record_count := replica_record_count + 1;
                            assert replica_record_count <=
                                   INSTRUMENTATION_MAX_TRANSACTIONS * 4
                                report "Instrumentation replica buffer capacity exceeded"
                                severity failure;
                            replica_records(
                                current_transaction_slot,
                                replica_index
                            ) := EMPTY_REPLICA_RECORD;
                            replica_records(
                                current_transaction_slot,
                                replica_index
                            ).transaction_index :=
                                current_transaction.transaction_index;
                            replica_records(
                                current_transaction_slot,
                                replica_index
                            ).request_sequence_id :=
                                current_transaction.request_sequence_id;
                            replica_records(
                                current_transaction_slot,
                                replica_index
                            ).replica_index := replica_index;
                            replica_records(
                                current_transaction_slot,
                                replica_index
                            ).fault_event_id :=
                                transaction_fault_ids(replica_index);
                            replica_records(
                                current_transaction_slot,
                                replica_index
                            ).commanded_profile :=
                                accepted_profiles(replica_index);
                            replica_records(
                                current_transaction_slot,
                                replica_index
                            ).raw_record := raw_replica_sample(replica_index);
                            replica_records(
                                current_transaction_slot,
                                replica_index
                            ).adapted_record :=
                                adapted_replica_sample(replica_index);
                            replica_records(
                                current_transaction_slot,
                                replica_index
                            ).record_sample_cycle := post_edge_cycle;

                            if adapter_valid_for_lane(replica_index) = '1' then
                                replica_records(
                                    current_transaction_slot,
                                    replica_index
                                ).adapted_valid_asserted := true;
                                replica_records(
                                    current_transaction_slot,
                                    replica_index
                                ).adapted_valid_assert_cycle := post_edge_cycle;
                                working_event_ids := (others => 0);
                                working_event_ids(replica_index) :=
                                    transaction_fault_ids(replica_index);
                                initialize_event(
                                    working_event,
                                    EVENT_ADAPTED_VALID_ASSERT,
                                    post_edge_cycle,
                                    current_transaction.transaction_index,
                                    now,
                                    EDGE_POST_RISING_SETTLED
                                );
                                working_event.replica_index := replica_index;
                                working_event.fault_profile :=
                                    accepted_profiles(replica_index);
                                emit_observation(
                                    event_records,
                                    event_record_count,
                                    next_event_index,
                                    event_signatures,
                                    observation_count,
                                    created_observation_id,
                                    working_event,
                                    working_event_ids,
                                    false
                                );
                            end if;
                        end loop;
                        replica_rows_captured := true;
                        assert replica_record_count =
                               accepted_transaction_count * 4
                            report "Each accepted request must have four B3 replica records"
                            severity failure;
                    elsif replica_rows_captured then
                        for replica_index in replica_index_t loop
                            if not replica_records(
                                current_transaction_slot,
                                replica_index
                            ).adapted_valid_asserted and
                               adapter_valid_for_lane(replica_index) = '1' then
                                replica_records(
                                    current_transaction_slot,
                                    replica_index
                                ).adapted_valid_asserted := true;
                                replica_records(
                                    current_transaction_slot,
                                    replica_index
                                ).adapted_valid_assert_cycle := post_edge_cycle;
                                working_event_ids := (others => 0);
                                working_event_ids(replica_index) :=
                                    transaction_fault_ids(replica_index);
                                initialize_event(
                                    working_event,
                                    EVENT_ADAPTED_VALID_ASSERT,
                                    post_edge_cycle,
                                    current_transaction.transaction_index,
                                    now,
                                    EDGE_POST_RISING_SETTLED
                                );
                                working_event.replica_index := replica_index;
                                working_event.fault_profile :=
                                    accepted_profiles(replica_index);
                                emit_observation(
                                    event_records,
                                    event_record_count,
                                    next_event_index,
                                    event_signatures,
                                    observation_count,
                                    created_observation_id,
                                    working_event,
                                    working_event_ids,
                                    false
                                );
                            end if;
                        end loop;
                    end if;

                    if response_valid = '1' then
                        if not current_transaction.response_produced then
                            current_transaction.response_produced := true;
                            current_transaction.response_production_cycle :=
                                post_edge_cycle;
                            current_transaction.response_sequence_id :=
                                response_sequence_id;
                            current_transaction.result_valid_value :=
                                result_valid;
                            current_transaction.result_data_value := result_data;
                            current_transaction.result_quality_value :=
                                result_quality;
                            current_transaction.diagnostic_event_value :=
                                diagnostic_event;
                            current_transaction.outlier_id_valid_value :=
                                outlier_id_valid_out;
                            current_transaction.outlier_id_value := outlier_id_out;

                            initialize_event(
                                working_event,
                                EVENT_RESPONSE_PRODUCTION,
                                post_edge_cycle,
                                current_transaction.transaction_index,
                                now,
                                EDGE_POST_RISING_SETTLED
                            );
                            working_event.response_sequence_id :=
                                response_sequence_id;
                            emit_observation(
                                event_records,
                                event_record_count,
                                next_event_index,
                                event_signatures,
                                observation_count,
                                created_observation_id,
                                working_event,
                                transaction_fault_ids,
                                false
                            );
                            current_transaction.response_production_observation_id :=
                                created_observation_id;

                            if diagnostic_event = '1' then
                                initialize_event(
                                    working_event,
                                    EVENT_DIAGNOSTIC,
                                    post_edge_cycle,
                                    current_transaction.transaction_index,
                                    now,
                                    EDGE_POST_RISING_SETTLED
                                );
                                working_event.response_sequence_id :=
                                    response_sequence_id;
                                emit_observation(
                                    event_records,
                                    event_record_count,
                                    next_event_index,
                                    event_signatures,
                                    observation_count,
                                    created_observation_id,
                                    working_event,
                                    transaction_fault_ids,
                                    false
                                );
                            end if;

                            if outlier_id_valid_out = '1' then
                                initialize_event(
                                    working_event,
                                    EVENT_OUTLIER_REPORTED,
                                    post_edge_cycle,
                                    current_transaction.transaction_index,
                                    now,
                                    EDGE_POST_RISING_SETTLED
                                );
                                working_event.reported_outlier_id :=
                                    outlier_id_out;
                                working_event.response_sequence_id :=
                                    response_sequence_id;
                                emit_observation(
                                    event_records,
                                    event_record_count,
                                    next_event_index,
                                    event_signatures,
                                    observation_count,
                                    created_observation_id,
                                    working_event,
                                    transaction_fault_ids,
                                    false
                                );
                            end if;
                            transactions(current_transaction_slot) :=
                                current_transaction;
                        else
                            assert response_sequence_id =
                                       current_transaction.response_sequence_id and
                                   result_valid =
                                       current_transaction.result_valid_value and
                                   result_data =
                                       current_transaction.result_data_value and
                                   result_quality =
                                       current_transaction.result_quality_value and
                                   diagnostic_event =
                                       current_transaction.diagnostic_event_value and
                                   outlier_id_valid_out =
                                       current_transaction.outlier_id_valid_value and
                                   outlier_id_out =
                                       current_transaction.outlier_id_value
                                report "Response record changed while held under backpressure"
                                severity failure;
                        end if;
                    elsif current_transaction.response_produced then
                        assert rst_n = '0'
                            report "Produced response disappeared before handshake or reset"
                            severity failure;
                    end if;
                end if;

                if late_adapter_pending /= "0000" then
                    for replica_index in replica_index_t loop
                        if late_adapter_pending(replica_index) = '1' and
                           adapter_valid_for_lane(replica_index) = '1' and
                           adapted_replica_sample(replica_index).sequence_id =
                               late_transaction_sequence_id then
                            replica_records(
                                late_transaction_slot,
                                replica_index
                            ).adapted_valid_asserted := true;
                            replica_records(
                                late_transaction_slot,
                                replica_index
                            ).adapted_valid_assert_cycle := post_edge_cycle;
                            working_event_ids := (others => 0);
                            working_event_ids(replica_index) :=
                                late_transaction_fault_ids(replica_index);
                            initialize_event(
                                working_event,
                                EVENT_ADAPTED_VALID_ASSERT,
                                post_edge_cycle,
                                late_transaction_index,
                                now,
                                EDGE_POST_RISING_SETTLED
                            );
                            working_event.replica_index := replica_index;
                            working_event.fault_profile :=
                                late_transaction_profiles(replica_index);
                            emit_observation(
                                event_records,
                                event_record_count,
                                next_event_index,
                                event_signatures,
                                observation_count,
                                created_observation_id,
                                working_event,
                                working_event_ids,
                                false
                            );
                            late_adapter_pending(replica_index) := '0';
                        end if;
                    end loop;
                end if;

                transition_fault_ids := transaction_fault_ids;
                for replica_index in replica_index_t loop
                    if transition_fault_ids(replica_index) = 0 then
                        transition_fault_ids(replica_index) :=
                            isolation_cause_fault_ids(replica_index);
                    end if;
                    if transition_fault_ids(replica_index) = 0 and
                       fault_episodes(replica_index).active then
                        transition_fault_ids(replica_index) :=
                            fault_episodes(replica_index).event_id;
                    end if;
                end loop;

                state_event_rows_start := event_record_count;
                for replica_index in replica_index_t loop
                    if pre_edge_isolated_mask(replica_index) = '0' and
                       isolated_replica_mask(replica_index) = '1' then
                        isolation_cause_fault_ids(replica_index) :=
                            transaction_fault_ids(replica_index);
                        working_event_ids := (others => 0);
                        working_event_ids(replica_index) :=
                            transition_fault_ids(replica_index);
                        initialize_event(
                            working_event,
                            EVENT_ISOLATION_TRANSITION,
                            post_edge_cycle,
                            edge_transaction_index,
                            now,
                            EDGE_POST_RISING_SETTLED
                        );
                        working_event.replica_index := replica_index;
                        working_event.mode_before := pre_edge_mode;
                        working_event.mode_after := system_mode;
                        working_event.active_mask_before := pre_edge_active_mask;
                        working_event.active_mask_after := active_replica_mask;
                        working_event.suspect_mask_before := pre_edge_suspect_mask;
                        working_event.suspect_mask_after := suspect_replica_mask;
                        working_event.isolated_mask_before :=
                            pre_edge_isolated_mask;
                        working_event.isolated_mask_after :=
                            isolated_replica_mask;
                        emit_observation(
                            event_records,
                            event_record_count,
                            next_event_index,
                            event_signatures,
                            observation_count,
                            created_observation_id,
                            working_event,
                            working_event_ids,
                            false
                        );
                    end if;
                end loop;

                if pre_edge_mode /= MODE_TRIPLEX_RECOVERED and
                   system_mode = MODE_TRIPLEX_RECOVERED and
                   active_replica_mask(3) = '1' and
                   isolated_replica_mask /= "0000" then
                    initialize_event(
                        working_event,
                        EVENT_PROMOTION_TRANSITION,
                        post_edge_cycle,
                        edge_transaction_index,
                        now,
                        EDGE_POST_RISING_SETTLED
                    );
                    working_event.mode_before := pre_edge_mode;
                    working_event.mode_after := system_mode;
                    working_event.active_mask_before := pre_edge_active_mask;
                    working_event.active_mask_after := active_replica_mask;
                    working_event.suspect_mask_before := pre_edge_suspect_mask;
                    working_event.suspect_mask_after := suspect_replica_mask;
                    working_event.isolated_mask_before := pre_edge_isolated_mask;
                    working_event.isolated_mask_after := isolated_replica_mask;
                    emit_observation(
                        event_records,
                        event_record_count,
                        next_event_index,
                        event_signatures,
                        observation_count,
                        created_observation_id,
                        working_event,
                        transition_fault_ids,
                        false
                    );
                end if;

                if pre_edge_mode /= system_mode then
                    initialize_event(
                        working_event,
                        EVENT_MODE_TRANSITION,
                        post_edge_cycle,
                        edge_transaction_index,
                        now,
                        EDGE_POST_RISING_SETTLED
                    );
                    working_event.mode_before := pre_edge_mode;
                    working_event.mode_after := system_mode;
                    working_event.active_mask_before := pre_edge_active_mask;
                    working_event.active_mask_after := active_replica_mask;
                    working_event.suspect_mask_before := pre_edge_suspect_mask;
                    working_event.suspect_mask_after := suspect_replica_mask;
                    working_event.isolated_mask_before := pre_edge_isolated_mask;
                    working_event.isolated_mask_after := isolated_replica_mask;
                    emit_observation(
                        event_records,
                        event_record_count,
                        next_event_index,
                        event_signatures,
                        observation_count,
                        created_observation_id,
                        working_event,
                        transition_fault_ids,
                        false
                    );
                end if;

                previous_state_event_rank := 0;
                for event_index in state_event_rows_start + 1 to
                                   event_record_count loop
                    state_event_rank := 0;
                    case event_records(event_index).event_kind is
                        when EVENT_ISOLATION_TRANSITION =>
                            state_event_rank := 1;
                        when EVENT_PROMOTION_TRANSITION =>
                            state_event_rank := 2;
                        when EVENT_MODE_TRANSITION =>
                            state_event_rank := 3;
                        when others =>
                            null;
                    end case;
                    if state_event_rank /= 0 then
                        assert state_event_rank >= previous_state_event_rank
                            report "Post-edge state events are out of schema order"
                            severity failure;
                        assert event_records(event_index).cycle_index =
                                   post_edge_cycle and
                               event_records(event_index).transaction_index =
                                   edge_transaction_index and
                               event_records(event_index).edge_phase =
                                   EDGE_POST_RISING_SETTLED
                            report "Post-edge state event has an invalid edge association"
                            severity failure;
                        previous_state_event_rank := state_event_rank;
                    end if;
                end loop;
                post_edge_state_last_event_index := event_record_count;

                if pending_reset_termination then
                    for replica_index in replica_index_t loop
                        lane_fault_id :=
                            pending_reset_fault_ids(replica_index);
                        if lane_fault_id /= 0 then
                            assert fault_lifecycle(lane_fault_id).replica_index =
                                       replica_index and
                                   fault_lifecycle(lane_fault_id).activation_count = 1 and
                                   fault_lifecycle(lane_fault_id).termination_count = 0
                                report "Invalid deferred fault-event reset termination"
                                severity failure;
                            working_event_ids := (others => 0);
                            working_event_ids(replica_index) := lane_fault_id;
                            initialize_event(
                                working_event,
                                EVENT_FAULT_RESET_TERMINATION,
                                pending_reset_cycle,
                                0,
                                pending_reset_time,
                                pending_reset_phase
                            );
                            working_event.replica_index := replica_index;
                            working_event.fault_profile :=
                                pending_reset_fault_profiles(replica_index);
                            state_event_rows_start := event_record_count;
                            emit_observation(
                                event_records,
                                event_record_count,
                                next_event_index,
                                event_signatures,
                                observation_count,
                                created_observation_id,
                                working_event,
                                working_event_ids,
                                false
                            );
                            for event_index in state_event_rows_start + 1 to
                                               event_record_count loop
                                assert event_index >
                                           post_edge_state_last_event_index and
                                       event_records(event_index).event_kind =
                                           EVENT_FAULT_RESET_TERMINATION and
                                       event_records(event_index).fault_event_id =
                                           lane_fault_id and
                                       event_records(event_index).cycle_index =
                                           pending_reset_cycle and
                                       event_records(event_index).simulation_time =
                                           pending_reset_time and
                                       event_records(event_index).edge_phase =
                                           pending_reset_phase
                                    report "Deferred fault termination lost its reset-edge identity"
                                    severity failure;
                            end loop;
                            fault_lifecycle(lane_fault_id).termination_count := 1;
                            fault_episodes(replica_index) :=
                                EMPTY_FAULT_EPISODE;
                        end if;
                    end loop;
                end if;

                if pending_reset_abort then
                    state_event_rows_start := event_record_count;
                    initialize_event(
                        working_event,
                        EVENT_RESET_ABORT,
                        pending_reset_cycle,
                        pending_reset_transaction_index,
                        pending_reset_time,
                        pending_reset_phase
                    );
                    emit_observation(
                        event_records,
                        event_record_count,
                        next_event_index,
                        event_signatures,
                        observation_count,
                        created_observation_id,
                        working_event,
                        pending_reset_transaction_ids,
                        false
                    );
                    for event_index in state_event_rows_start + 1 to
                                       event_record_count loop
                        assert event_index >
                                   post_edge_state_last_event_index and
                               event_records(event_index).event_kind =
                                   EVENT_RESET_ABORT and
                               event_records(event_index).transaction_index =
                                   pending_reset_transaction_index and
                               event_records(event_index).cycle_index =
                                   pending_reset_cycle and
                               event_records(event_index).simulation_time =
                                   pending_reset_time and
                               event_records(event_index).edge_phase =
                                   pending_reset_phase
                            report "Deferred reset abort lost its reset-edge identity"
                            severity failure;
                    end loop;
                end if;

                pending_reset_termination := false;
                pending_reset_abort := false;
                pending_reset_fault_ids := (others => 0);
                pending_reset_transaction_ids := (others => 0);
                pending_reset_transaction_index := 0;

                if rst_n = '0' then
                    isolation_cause_fault_ids := (others => 0);
                end if;

                if current_transaction_open then
                    transactions(current_transaction_slot) :=
                        current_transaction;
                end if;
                post_edge_pending := false;
            end if;

            if simulation_done'event and simulation_done = '1' then
                assert late_adapter_pending = "0000"
                    report "A delayed adapter response was not recorded before run end"
                    severity failure;
                if current_transaction_open then
                    if current_transaction.response_produced then
                        current_transaction.terminal_status :=
                            TX_PRODUCED_UNCONSUMED_AT_RUN_END;
                    else
                        current_transaction.terminal_status :=
                            TX_NO_RESPONSE_AT_RUN_END;
                    end if;
                    transactions(current_transaction_slot) :=
                        current_transaction;
                    current_transaction_open := false;
                end if;

                working_event_ids := (others => 0);
                any_event_fault := false;
                for replica_index in replica_index_t loop
                    if fault_episodes(replica_index).active then
                        working_event_ids(replica_index) :=
                            fault_episodes(replica_index).event_id;
                        any_event_fault := true;
                    end if;
                end loop;
                initialize_event(
                    working_event,
                    EVENT_RUN_END,
                    cycle_counter,
                    0,
                    now,
                    EDGE_BETWEEN_EDGES
                );
                emit_observation(
                    event_records,
                    event_record_count,
                    next_event_index,
                    event_signatures,
                    observation_count,
                    created_observation_id,
                    working_event,
                    working_event_ids,
                    not any_event_fault
                );

                assert transaction_record_count =
                       accepted_transaction_count and
                       request_accept_event_count =
                       accepted_transaction_count
                    report "Accepted request, transaction, and REQUEST_ACCEPT counts differ"
                    severity failure;
                assert replica_record_count =
                       accepted_transaction_count * 4
                    report "Replica record count does not equal four per accepted B3 request"
                    severity failure;
                assert event_record_count <= INSTRUMENTATION_MAX_EVENTS
                    report "Instrumentation event buffer capacity exceeded"
                    severity failure;

                for transaction_index in 1 to transaction_record_count loop
                    assert transactions(transaction_index).transaction_index =
                           transaction_index
                        report "Stored transaction index is not monotonic"
                        severity failure;
                    assert transactions(transaction_index).terminal_status /=
                           TX_OPEN
                        report "A transaction buffer entry was not finalized"
                        severity failure;
                    if transactions(transaction_index).close_observed then
                        assert transactions(transaction_index).close_cycle =
                                   transactions(transaction_index).accepted_cycle +
                                       LANE_RESPONSE_TIMEOUT_CYCLES and
                               transactions(transaction_index).post_close_captured
                            report "Pre-close and post-close state capture is incomplete"
                            severity failure;
                    end if;
                    for replica_index in replica_index_t loop
                        assert replica_records(
                                   transaction_index,
                                   replica_index
                               ).transaction_index = transaction_index and
                               replica_records(
                                   transaction_index,
                                   replica_index
                               ).replica_index = replica_index
                            report "Replica buffer is missing or misindexed"
                            severity failure;
                    end loop;
                end loop;

                for event_index in 1 to event_record_count loop
                    assert event_records(event_index).event_index = event_index and
                           event_records(event_index).observation_id > 0 and
                           event_records(event_index).observation_id <=
                               observation_count
                        report "Event row index or observation ID is invalid"
                        severity failure;
                    assert event_signatures(
                               event_records(event_index).observation_id
                           ).assigned and
                           event_records(event_index).event_kind =
                               event_signatures(
                                   event_records(event_index).observation_id
                               ).event_kind and
                           event_records(event_index).cycle_index =
                               event_signatures(
                                   event_records(event_index).observation_id
                               ).cycle_index and
                           event_records(event_index).transaction_index =
                               event_signatures(
                                   event_records(event_index).observation_id
                               ).transaction_index and
                           event_records(event_index).simulation_time =
                               event_signatures(
                                   event_records(event_index).observation_id
                               ).simulation_time and
                           event_records(event_index).edge_phase =
                               event_signatures(
                                   event_records(event_index).observation_id
                               ).edge_phase
                        report "Association rows do not share one observation signature"
                        severity failure;
                end loop;

                for fault_event_id in 1 to next_fault_event_id loop
                    assert fault_lifecycle(fault_event_id).activation_count = 1 and
                           fault_lifecycle(fault_event_id).termination_count <= 1
                        report "Fault event activation or termination count is invalid"
                        severity failure;
                end loop;

                if OUTPUT_DIRECTORY'length > 0 then
                    assert not post_edge_pending and not close_post_pending
                        report "CSV output reached run end before edge sampling settled"
                        severity failure;

                    for fault_event_id in 1 to next_fault_event_id loop
                        fault_lifecycle(fault_event_id).activation_profile_loaded :=
                            false;
                    end loop;
                    for event_index in 1 to event_record_count loop
                        if event_records(event_index).event_kind =
                               EVENT_FAULT_ACTIVATION then
                            lane_fault_id :=
                                event_records(event_index).fault_event_id;
                            assert lane_fault_id > 0 and
                                   lane_fault_id <= next_fault_event_id and
                                   not fault_lifecycle(lane_fault_id).
                                       activation_profile_loaded
                                report "Fault activation profile lookup is invalid"
                                severity failure;
                            fault_lifecycle(lane_fault_id).activation_profile :=
                                event_records(event_index).fault_profile;
                            fault_lifecycle(lane_fault_id).
                                activation_profile_loaded := true;
                        end if;
                    end loop;
                    for fault_event_id in 1 to next_fault_event_id loop
                        assert fault_lifecycle(fault_event_id).
                                   activation_profile_loaded
                            report "Fault event has no activation profile for CSV output"
                            severity failure;
                    end loop;

                    file_open(
                        transactions_open_status,
                        transactions_output,
                        OUTPUT_DIRECTORY & "/transactions.csv",
                        write_mode
                    );
                    assert transactions_open_status = open_ok
                        report "Unable to open transactions.csv for writing"
                        severity failure;
                    file_open(
                        replica_records_open_status,
                        replica_records_output,
                        OUTPUT_DIRECTORY & "/replica_records.csv",
                        write_mode
                    );
                    assert replica_records_open_status = open_ok
                        report "Unable to open replica_records.csv for writing"
                        severity failure;
                    file_open(
                        events_open_status,
                        events_output,
                        OUTPUT_DIRECTORY & "/events.csv",
                        write_mode
                    );
                    assert events_open_status = open_ok
                        report "Unable to open events.csv for writing"
                        severity failure;

                    write(
                        output_line,
                        string'("run_id,profile_id,scenario_id,transaction_index,request_sequence_id,accepted_cycle,accepted_sample,golden_result,response_produced,response_production_cycle,response_handshake,response_handshake_cycle,response_sequence_id,result_valid,result_data,result_quality,diagnostic_event,outlier_id_valid,outlier_id,transaction_close_cycle,pre_close_mode,post_close_mode,pre_close_active_mask,post_close_active_mask,pre_close_suspect_mask,post_close_suspect_mask,pre_close_isolated_mask,post_close_isolated_mask,pre_close_standby_ready,post_close_standby_ready,reset_aborted,reset_abort_cycle,transaction_terminal_status")
                    );
                    writeline(transactions_output, output_line);
                    write(
                        output_line,
                        string'("run_id,profile_id,scenario_id,fault_event_id,transaction_index,request_sequence_id,replica_id,replica_present,commanded_fault_type,commanded_fault_enabled,commanded_data_xor_mask,commanded_sequence_xor_mask,commanded_delay_cycles,raw_record_valid,raw_sequence_id,raw_data,adapted_record_valid,adapted_sequence_id,adapted_data,record_sample_cycle,adapted_valid_assert_cycle")
                    );
                    writeline(replica_records_output, output_line);
                    write(
                        output_line,
                        string'("run_id,observation_id,fault_event_id,event_index,cycle_index,simulation_time,edge_phase,transaction_index,event_type,replica_id,fault_type,reported_outlier_id,response_sequence_id,mode_before,mode_after,active_mask_before,active_mask_after,suspect_mask_before,suspect_mask_after,isolated_mask_before,isolated_mask_after,detail_code")
                    );
                    writeline(events_output, output_line);

                    for transaction_index in 1 to transaction_record_count loop
                        output_transaction := transactions(transaction_index);
                        first_output_field := true;
                        append_csv_field(output_line, first_output_field, RUN_ID);
                        append_csv_field(output_line, first_output_field, PROFILE_ID);
                        append_csv_field(output_line, first_output_field, SCENARIO_ID);
                        append_csv_field(
                            output_line,
                            first_output_field,
                            decimal_text(output_transaction.transaction_index)
                        );
                        append_csv_field(
                            output_line,
                            first_output_field,
                            hex16_text(output_transaction.request_sequence_id)
                        );
                        append_csv_field(
                            output_line,
                            first_output_field,
                            decimal_text(output_transaction.accepted_cycle)
                        );
                        append_csv_field(
                            output_line,
                            first_output_field,
                            hex16_text(output_transaction.accepted_sample)
                        );
                        append_csv_field(
                            output_line,
                            first_output_field,
                            hex16_text(output_transaction.golden_result_value)
                        );
                        append_csv_field(
                            output_line,
                            first_output_field,
                            boolean_text(output_transaction.response_produced)
                        );
                        if output_transaction.response_produced then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                decimal_text(
                                    output_transaction.response_production_cycle
                                )
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        append_csv_field(
                            output_line,
                            first_output_field,
                            boolean_text(output_transaction.response_handshake)
                        );
                        if output_transaction.response_handshake then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                decimal_text(
                                    output_transaction.response_handshake_cycle
                                )
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if output_transaction.response_produced then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                hex16_text(
                                    output_transaction.response_sequence_id
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                bit_text(output_transaction.result_valid_value)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                hex16_text(output_transaction.result_data_value)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                quality_text(
                                    output_transaction.result_quality_value
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                bit_text(
                                    output_transaction.diagnostic_event_value
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                bit_text(output_transaction.outlier_id_valid_value)
                            );
                            if output_transaction.outlier_id_valid_value = '1' then
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    binary_text(output_transaction.outlier_id_value)
                                );
                            else
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    "NA"
                                );
                            end if;
                        else
                            for response_field_index in 1 to 7 loop
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    "NA"
                                );
                            end loop;
                        end if;
                        if output_transaction.close_observed then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                decimal_text(output_transaction.close_cycle)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                mode_text(output_transaction.pre_close_mode)
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if output_transaction.post_close_captured then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                mode_text(output_transaction.post_close_mode)
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if output_transaction.close_observed then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(
                                    output_transaction.pre_close_active_mask
                                )
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if output_transaction.post_close_captured then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(
                                    output_transaction.post_close_active_mask
                                )
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if output_transaction.close_observed then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(
                                    output_transaction.pre_close_suspect_mask
                                )
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if output_transaction.post_close_captured then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(
                                    output_transaction.post_close_suspect_mask
                                )
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if output_transaction.close_observed then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(
                                    output_transaction.pre_close_isolated_mask
                                )
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if output_transaction.post_close_captured then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(
                                    output_transaction.post_close_isolated_mask
                                )
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if output_transaction.close_observed then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                bit_text(
                                    output_transaction.pre_close_standby_ready
                                )
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if output_transaction.post_close_captured then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                bit_text(
                                    output_transaction.post_close_standby_ready
                                )
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        append_csv_field(
                            output_line,
                            first_output_field,
                            boolean_text(output_transaction.reset_aborted)
                        );
                        if output_transaction.reset_aborted then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                decimal_text(
                                    output_transaction.reset_abort_cycle
                                )
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        append_csv_field(
                            output_line,
                            first_output_field,
                            terminal_status_text(
                                output_transaction.terminal_status
                            )
                        );
                        assert not first_output_field
                            report "Transaction CSV row has no fields"
                            severity failure;
                        writeline(transactions_output, output_line);
                    end loop;

                    for transaction_index in 1 to transaction_record_count loop
                        for replica_index in replica_index_t loop
                            output_replica :=
                                replica_records(transaction_index, replica_index);
                            first_output_field := true;
                            append_csv_field(output_line, first_output_field, RUN_ID);
                            append_csv_field(output_line, first_output_field, PROFILE_ID);
                            append_csv_field(output_line, first_output_field, SCENARIO_ID);
                            if output_replica.fault_event_id = 0 then
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    "NA"
                                );
                            else
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    identifier_text("FE", output_replica.fault_event_id)
                                );
                            end if;
                            append_csv_field(
                                output_line,
                                first_output_field,
                                decimal_text(output_replica.transaction_index)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                hex16_text(output_replica.request_sequence_id)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                replica_text(output_replica.replica_index)
                            );
                            append_csv_field(output_line, first_output_field, "1");
                            append_csv_field(
                                output_line,
                                first_output_field,
                                command_fault_type_text(
                                    output_replica.commanded_profile.fault_type
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                bit_text(output_replica.commanded_profile.enabled)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                hex16_text(
                                    output_replica.commanded_profile.data_xor_mask
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                hex16_text(
                                    output_replica.commanded_profile.sequence_xor_mask
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                decimal_text(
                                    output_replica.commanded_profile.delay_cycles
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                bit_text(output_replica.raw_record.valid)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                hex16_text(output_replica.raw_record.sequence_id)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                hex16_text(output_replica.raw_record.data)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                bit_text(output_replica.adapted_record.valid)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                hex16_text(
                                    output_replica.adapted_record.sequence_id
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                hex16_text(output_replica.adapted_record.data)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                decimal_text(output_replica.record_sample_cycle)
                            );
                            if output_replica.adapted_valid_asserted then
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    decimal_text(
                                        output_replica.adapted_valid_assert_cycle
                                    )
                                );
                            else
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    "NA"
                                );
                            end if;
                            assert not first_output_field
                                report "Replica CSV row has no fields"
                                severity failure;
                            writeline(replica_records_output, output_line);
                        end loop;
                    end loop;

                    for event_index in 1 to event_record_count loop
                        output_event := event_records(event_index);
                        if output_event.fault_event_id = 0 then
                            output_fault_profile := NORMAL_FAULT_PROFILE;
                        else
                            assert output_event.fault_event_id <=
                                       next_fault_event_id and
                                   fault_lifecycle(
                                       output_event.fault_event_id
                                   ).activation_profile_loaded
                                report "Event references an unknown fault episode"
                                severity failure;
                            output_fault_profile :=
                                fault_lifecycle(
                                    output_event.fault_event_id
                                ).activation_profile;
                        end if;
                        first_output_field := true;
                        append_csv_field(output_line, first_output_field, RUN_ID);
                        append_csv_field(
                            output_line,
                            first_output_field,
                            identifier_text("OB", output_event.observation_id)
                        );
                        if output_event.fault_event_id = 0 then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                identifier_text("FE", output_event.fault_event_id)
                            );
                        end if;
                        append_csv_field(
                            output_line,
                            first_output_field,
                            decimal_text(output_event.event_index)
                        );
                        append_csv_field(
                            output_line,
                            first_output_field,
                            decimal_text(output_event.cycle_index)
                        );
                        append_csv_field(
                            output_line,
                            first_output_field,
                            time'image(output_event.simulation_time)
                        );
                        append_csv_field(
                            output_line,
                            first_output_field,
                            edge_phase_text(output_event.edge_phase)
                        );
                        if output_event.transaction_index = 0 then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                decimal_text(output_event.transaction_index)
                            );
                        end if;
                        append_csv_field(
                            output_line,
                            first_output_field,
                            event_type_text(output_event.event_kind)
                        );
                        append_csv_field(
                            output_line,
                            first_output_field,
                            replica_text(output_event.replica_index)
                        );
                        if output_event.fault_event_id = 0 then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                logical_fault_type_text(output_fault_profile)
                            );
                        end if;
                        if output_event.event_kind = EVENT_OUTLIER_REPORTED then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(output_event.reported_outlier_id)
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if output_event.event_kind = EVENT_RESPONSE_PRODUCTION or
                           output_event.event_kind = EVENT_RESPONSE_HANDSHAKE or
                           output_event.event_kind = EVENT_DIAGNOSTIC or
                           output_event.event_kind = EVENT_OUTLIER_REPORTED then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                hex16_text(output_event.response_sequence_id)
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        if event_has_state_snapshot(output_event.event_kind) then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                mode_text(
                                    output_event.mode_before,
                                    output_event.event_kind =
                                        EVENT_MODE_TRANSITION and
                                    output_event.cycle_index = 0
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                mode_text(output_event.mode_after)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(
                                    output_event.active_mask_before,
                                    output_event.event_kind =
                                        EVENT_MODE_TRANSITION and
                                    output_event.cycle_index = 0
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(output_event.active_mask_after)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(
                                    output_event.suspect_mask_before,
                                    output_event.event_kind =
                                        EVENT_MODE_TRANSITION and
                                    output_event.cycle_index = 0
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(output_event.suspect_mask_after)
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(
                                    output_event.isolated_mask_before,
                                    output_event.event_kind =
                                        EVENT_MODE_TRANSITION and
                                    output_event.cycle_index = 0
                                )
                            );
                            append_csv_field(
                                output_line,
                                first_output_field,
                                binary_text(output_event.isolated_mask_after)
                            );
                        else
                            for state_field_index in 1 to 8 loop
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    "NA"
                                );
                            end loop;
                        end if;

                        if output_event.event_kind = EVENT_FAULT_ACTIVATION and
                           output_fault_profile.delay_cycles > 0 then
                            if output_fault_profile.enabled = '1' and
                               output_fault_profile.fault_type /= "00" then
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    "COMBINED_CONTROL"
                                );
                            else
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    "DELAY_ONLY"
                                );
                            end if;
                        elsif output_event.event_kind = EVENT_RESET_ABORT then
                            assert output_event.transaction_index > 0 and
                                   output_event.transaction_index <=
                                       transaction_record_count
                                report "Reset-abort event has no transaction record"
                                severity failure;
                            if transactions(
                                   output_event.transaction_index
                               ).response_produced then
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    "RESET_AFTER_PRODUCTION"
                                );
                            else
                                append_csv_field(
                                    output_line,
                                    first_output_field,
                                    "RESET_BEFORE_PRODUCTION"
                                );
                            end if;
                        elsif (output_event.event_kind =
                                   EVENT_ISOLATION_TRANSITION or
                               output_event.event_kind =
                                   EVENT_PROMOTION_TRANSITION or
                               output_event.event_kind =
                                   EVENT_MODE_TRANSITION) and
                              output_event.mode_before /=
                                  output_event.mode_after and
                              output_event.mode_before /= "UUUU" and
                              output_event.active_mask_before /= "UUUU" and
                              output_event.suspect_mask_before /= "UUUU" and
                              output_event.isolated_mask_before /= "UUUU" and
                              (output_event.active_mask_before /=
                                   output_event.active_mask_after or
                               output_event.suspect_mask_before /=
                                   output_event.suspect_mask_after or
                               output_event.isolated_mask_before /=
                                   output_event.isolated_mask_after) then
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "MODE_AND_MASK_CHANGED"
                            );
                        else
                            append_csv_field(
                                output_line,
                                first_output_field,
                                "NA"
                            );
                        end if;
                        assert not first_output_field
                            report "Event CSV row has no fields"
                            severity failure;
                        writeline(events_output, output_line);
                    end loop;

                    file_close(transactions_output);
                    file_close(replica_records_output);
                    file_close(events_output);
                end if;
                monitor_finished := true;
            end if;
        end loop;
        wait;
    end process instrumentation_monitor;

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
        variable sensitivity_sample : std_logic_vector(15 downto 0);
        variable sensitivity_sequence : std_logic_vector(15 downto 0);
        variable target_active_mask : std_logic_vector(3 downto 0);
        variable target_isolated_mask : std_logic_vector(3 downto 0);
        variable target_suspect_mask : std_logic_vector(3 downto 0);
        variable target_outlier_id : std_logic_vector(1 downto 0);
        variable expected_sensitivity_mode : system_mode_t;
        variable expected_sensitivity_quality : result_quality_t;
        variable expected_sensitivity_diagnostic : std_logic;
        variable expected_sensitivity_outlier : std_logic;

        procedure sensitivity_reset(scenario_name : in string) is
        begin
            wait until falling_edge(clk);
            rst_n <= '0';
            sample_valid <= '0';
            response_ready <= '0';
            fault_enable_a <= '0';
            fault_enable_b <= '0';
            fault_enable_c <= '0';
            fault_enable_d <= '0';
            fault_type_a <= "00";
            fault_type_b <= "00";
            fault_type_c <= "00";
            fault_type_d <= "00";
            data_xor_mask_a <= (others => '0');
            data_xor_mask_b <= (others => '0');
            data_xor_mask_c <= (others => '0');
            data_xor_mask_d <= (others => '0');
            sequence_xor_mask_a <= (others => '0');
            sequence_xor_mask_b <= (others => '0');
            sequence_xor_mask_c <= (others => '0');
            sequence_xor_mask_d <= (others => '0');
            delay_cycles_a <= 0;
            delay_cycles_b <= 0;
            delay_cycles_c <= 0;
            delay_cycles_d <= 0;
            wait until rising_edge(clk);
            wait for 1 ns;
            check_reset_public_state(scenario_name);
            wait until falling_edge(clk);
            rst_n <= '1';
            wait_for_nominal_after_reset(scenario_name);
            assert active_replica_mask = "0111" and
                   suspect_replica_mask = "0000" and
                   isolated_replica_mask = "0000" and
                   standby_ready = '0'
                report scenario_name & ": reset release did not restore initial triplex"
                severity error;
        end procedure sensitivity_reset;

        procedure sensitivity_submit_a(
            scenario_name : in string;
            sample_value : in std_logic_vector(15 downto 0);
            sequence_value : in std_logic_vector(15 downto 0);
            faulted : in boolean;
            delay_value : in natural
        ) is
        begin
            if faulted then
                submit_initial_profile_and_wait(
                    scenario_name, sample_value, sequence_value,
                    '1', "01", x"0001", x"0000", delay_value, false,
                    sample_data, sample_sequence_id, sample_valid,
                    fault_enable_a, fault_type_a, data_xor_mask_a,
                    sequence_xor_mask_a, delay_cycles_a
                );
            else
                submit_initial_profile_and_wait(
                    scenario_name, sample_value, sequence_value,
                    '0', "00", x"0000", x"0000", delay_value, false,
                    sample_data, sample_sequence_id, sample_valid,
                    fault_enable_a, fault_type_a, data_xor_mask_a,
                    sequence_xor_mask_a, delay_cycles_a
                );
            end if;
        end procedure sensitivity_submit_a;

        procedure sensitivity_submit_outlier(
            target : in natural range 0 to 2;
            scenario_name : in string;
            sample_value : in std_logic_vector(15 downto 0);
            sequence_value : in std_logic_vector(15 downto 0)
        ) is
        begin
            if target = 0 then
                sensitivity_submit_a(
                    scenario_name, sample_value, sequence_value, true, 0
                );
            else
                submit_initial_triplex_b_c_profile_and_wait(
                    scenario_name,
                    sample_value,
                    sequence_value,
                    std_logic_vector(to_unsigned(target, 2)),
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
                    delay_cycles_c,
                    true
                );
            end if;
        end procedure sensitivity_submit_outlier;

        procedure sensitivity_submit_clean(
            target : in natural range 0 to 2;
            scenario_name : in string;
            sample_value : in std_logic_vector(15 downto 0);
            sequence_value : in std_logic_vector(15 downto 0);
            d_suppressed : in boolean := true
        ) is
        begin
            if target = 0 then
                sensitivity_submit_a(
                    scenario_name, sample_value, sequence_value, false, 0
                );
            else
                submit_initial_triplex_b_c_profile_and_wait(
                    scenario_name,
                    sample_value,
                    sequence_value,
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
                    delay_cycles_c,
                    d_suppressed
                );
            end if;
        end procedure sensitivity_submit_clean;

        procedure wait_for_sensitivity_a_record(
            scenario_name : in string;
            sequence_value : in std_logic_vector(15 downto 0)
        ) is
            variable record_seen : boolean := false;
        begin
            for wait_cycle in 1 to 6 loop
                if adapter_a_valid = '1' and
                   adapter_a_sequence_id = sequence_value then
                    record_seen := true;
                    exit;
                end if;
                wait until rising_edge(clk);
                wait for 1 ns;
            end loop;
            assert record_seen
                report scenario_name & ": delayed A record was not observed"
                severity error;
        end procedure wait_for_sensitivity_a_record;
    begin
        assert SENSITIVITY_ONLY or MISMATCH_PERSISTENCE >= 2
            report "Transient and pre-threshold outlier tests require MISMATCH_PERSISTENCE >= 2"
            severity failure;
        assert SENSITIVITY_ONLY or STANDBY_QUALIFY_SAMPLES >= 2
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

        if SENSITIVITY_ONLY then
            for delay_index in 1 to 3 loop
                sensitivity_sample := std_logic_vector(
                    to_unsigned(16#8000# + delay_index * 16, 16)
                );
                sensitivity_sequence := std_logic_vector(
                    to_unsigned(16#8100# + delay_index, 16)
                );
                sensitivity_submit_a(
                    "W sensitivity fixed-delay case",
                    sensitivity_sample,
                    sensitivity_sequence,
                    false,
                    delay_index
                );
                assert result_valid = '1' and
                       response_sequence_id = sensitivity_sequence and
                       result_data = golden_result(sensitivity_sample, CAL_OFFSET)
                    report "B3 W sensitivity response or active set was incorrect"
                    severity error;
                if outlier_id_valid_out = '1' then
                    if MISMATCH_PERSISTENCE = 1 then
                        assert result_quality = RESULT_QUALITY_DEGRADED and
                               diagnostic_event = '1' and
                               outlier_id_out = REPLICA_A_ID and
                               system_mode = MODE_DEGRADED_DUPLEX and
                               active_replica_mask = "0110" and
                               suspect_replica_mask = "0000" and
                               isolated_replica_mask = "0001"
                            report "B3 M=1 delayed-validity close did not isolate after its response"
                            severity error;
                    else
                        assert result_quality = RESULT_QUALITY_NOMINAL and
                               diagnostic_event = '1' and
                               outlier_id_out = REPLICA_A_ID and
                               system_mode = MODE_TRIPLEX_SUSPECT and
                               active_replica_mask = "0111" and
                               suspect_replica_mask = "0001" and
                               isolated_replica_mask = "0000"
                            report "B3 delayed-validity diagnosis did not match the observed response"
                            severity error;
                    end if;
                else
                    assert result_quality = RESULT_QUALITY_NOMINAL and
                           diagnostic_event = '0' and
                           system_mode = MODE_TRIPLEX_NOMINAL and
                           active_replica_mask = "0111" and
                           suspect_replica_mask = "0000"
                        report "B3 delayed-validity case caused an unexpected state transition"
                        severity error;
                end if;
                consume_response(response_ready);
                wait_for_sensitivity_a_record(
                    "W sensitivity fixed-delay case",
                    sensitivity_sequence
                );
                assert adapter_a_data =
                           golden_result(sensitivity_sample, CAL_OFFSET)
                    report "B3 delayed-validity record did not retain the current result"
                    severity error;

                sensitivity_sample := std_logic_vector(
                    to_unsigned(16#8008# + delay_index * 16, 16)
                );
                sensitivity_sequence := std_logic_vector(
                    to_unsigned(16#8110# + delay_index, 16)
                );
                sensitivity_submit_a(
                    "W sensitivity restoration",
                    sensitivity_sample,
                    sensitivity_sequence,
                    false,
                    0
                );
                if isolated_replica_mask = "0001" then
                    check_response(
                        "W sensitivity restoration",
                        sensitivity_sequence,
                        golden_result(sensitivity_sample, CAL_OFFSET),
                        RESULT_QUALITY_DEGRADED,
                        '0',
                        '0',
                        "00",
                        MODE_SPARE_QUALIFYING,
                        "0110",
                        "0000",
                        "0001"
                    );
                else
                    check_response(
                        "W sensitivity restoration",
                        sensitivity_sequence,
                        golden_result(sensitivity_sample, CAL_OFFSET),
                        RESULT_QUALITY_NOMINAL,
                        '0',
                        '0',
                        "00",
                        MODE_TRIPLEX_NOMINAL,
                        "0111",
                        "0000",
                        "0000"
                    );
                end if;
                consume_response(response_ready);
                sensitivity_reset("W sensitivity case reset");
            end loop;

            if STANDBY_QUALIFY_SAMPLES > 1 then
            for target in 0 to 2 loop
                sensitivity_reset("M sensitivity target reset");
                case target is
                    when 0 =>
                        target_active_mask := "0110";
                        target_isolated_mask := "0001";
                        target_suspect_mask := "0001";
                        target_outlier_id := REPLICA_A_ID;
                    when 1 =>
                        target_active_mask := "0101";
                        target_isolated_mask := "0010";
                        target_suspect_mask := "0010";
                        target_outlier_id := REPLICA_B_ID;
                    when others =>
                        target_active_mask := "0011";
                        target_isolated_mask := "0100";
                        target_suspect_mask := "0100";
                        target_outlier_id := REPLICA_C_ID;
                end case;
                wait until falling_edge(clk);
                fault_enable_d <= '1';
                fault_type_d <= "10";
                data_xor_mask_d <= (others => '0');
                sequence_xor_mask_d <= (others => '0');
                delay_cycles_d <= 0;

                for mismatch_index in 1 to 9 loop
                    sensitivity_sample := std_logic_vector(
                        to_unsigned(16#7200# + target * 16 + mismatch_index, 16)
                    );
                    sensitivity_sequence := std_logic_vector(
                        to_unsigned(16#8200# + target * 16 + mismatch_index, 16)
                    );
                    if mismatch_index <= 4 then
                        sensitivity_submit_outlier(
                            target,
                            "M sensitivity fixed four-close episode",
                            sensitivity_sample,
                            sensitivity_sequence
                        );
                    else
                        sensitivity_submit_clean(
                            target,
                            "M sensitivity restoration and healthy suffix",
                            sensitivity_sample,
                            sensitivity_sequence
                        );
                    end if;

                    if mismatch_index < MISMATCH_PERSISTENCE then
                        expected_sensitivity_quality := RESULT_QUALITY_NOMINAL;
                        expected_sensitivity_mode := MODE_TRIPLEX_SUSPECT;
                        expected_sensitivity_diagnostic := '1';
                        expected_sensitivity_outlier := '1';
                        check_response(
                            "M sensitivity pre-threshold close",
                            sensitivity_sequence,
                            golden_result(sensitivity_sample, CAL_OFFSET),
                            expected_sensitivity_quality,
                            expected_sensitivity_diagnostic,
                            expected_sensitivity_outlier,
                            target_outlier_id,
                            expected_sensitivity_mode,
                            "0111",
                            target_suspect_mask,
                            "0000"
                        );
                    elsif mismatch_index = MISMATCH_PERSISTENCE then
                        expected_sensitivity_quality := RESULT_QUALITY_DEGRADED;
                        expected_sensitivity_mode := MODE_DEGRADED_DUPLEX;
                        expected_sensitivity_diagnostic := '1';
                        expected_sensitivity_outlier := '1';
                        check_response(
                            "M sensitivity isolation close",
                            sensitivity_sequence,
                            golden_result(sensitivity_sample, CAL_OFFSET),
                            expected_sensitivity_quality,
                            expected_sensitivity_diagnostic,
                            expected_sensitivity_outlier,
                            target_outlier_id,
                            expected_sensitivity_mode,
                            target_active_mask,
                            "0000",
                            target_isolated_mask
                        );
                    else
                        expected_sensitivity_diagnostic := '0';
                        expected_sensitivity_outlier := '0';
                        expected_sensitivity_quality := RESULT_QUALITY_DEGRADED;
                        expected_sensitivity_mode := MODE_SPARE_QUALIFYING;
                        check_response(
                            "M sensitivity healthy-survivor suffix",
                            sensitivity_sequence,
                            golden_result(sensitivity_sample, CAL_OFFSET),
                            expected_sensitivity_quality,
                            expected_sensitivity_diagnostic,
                            expected_sensitivity_outlier,
                            "00",
                            expected_sensitivity_mode,
                            target_active_mask,
                            "0000",
                            target_isolated_mask
                        );
                    end if;
                    consume_response(response_ready);
                end loop;

                wait until falling_edge(clk);
                fault_enable_d <= '0';
                fault_type_d <= "00";
                data_xor_mask_d <= (others => '0');
                sequence_xor_mask_d <= (others => '0');
                delay_cycles_d <= 0;
                sensitivity_sample := x"72F0";
                sensitivity_sequence := std_logic_vector(
                    to_unsigned(16#82F0# + target, 16)
                );
                sensitivity_submit_clean(
                    target,
                    "M sensitivity first post-promotion transaction",
                    sensitivity_sample,
                    sensitivity_sequence,
                    false
                );
                check_response(
                    "M sensitivity restored-standby transaction",
                    sensitivity_sequence,
                    golden_result(sensitivity_sample, CAL_OFFSET),
                    RESULT_QUALITY_DEGRADED,
                    '0',
                    '0',
                    "00",
                    MODE_SPARE_QUALIFYING,
                    target_active_mask,
                    "0000",
                    target_isolated_mask
                );
                consume_response(response_ready);
            end loop;
            end if;

            sensitivity_reset("Q sensitivity scenario reset");
            wait until falling_edge(clk);
            fault_enable_d <= '1';
            fault_type_d <= "10";
            data_xor_mask_d <= (others => '0');
            sequence_xor_mask_d <= (others => '0');
            delay_cycles_d <= 0;
            for mismatch_index in 1 to 4 loop
                sensitivity_sample := std_logic_vector(
                    to_unsigned(16#9000# + mismatch_index, 16)
                );
                sensitivity_sequence := std_logic_vector(
                    to_unsigned(16#9100# + mismatch_index, 16)
                );
                sensitivity_submit_a(
                    "Q sensitivity fixed A isolation episode",
                    sensitivity_sample,
                    sensitivity_sequence,
                    true,
                    0
                );
                if mismatch_index < MISMATCH_PERSISTENCE then
                    check_response(
                        "Q sensitivity pre-threshold close",
                        sensitivity_sequence,
                        golden_result(sensitivity_sample, CAL_OFFSET),
                        RESULT_QUALITY_NOMINAL,
                        '1',
                        '1',
                        REPLICA_A_ID,
                        MODE_TRIPLEX_SUSPECT,
                        "0111",
                        "0001",
                        "0000"
                    );
                elsif mismatch_index = MISMATCH_PERSISTENCE then
                    check_response(
                        "Q sensitivity isolation close",
                        sensitivity_sequence,
                        golden_result(sensitivity_sample, CAL_OFFSET),
                        RESULT_QUALITY_DEGRADED,
                        '1',
                        '1',
                        REPLICA_A_ID,
                        MODE_DEGRADED_DUPLEX,
                        "0110",
                        "0000",
                        "0001"
                    );
                else
                    check_response(
                        "Q sensitivity qualification blocked by D",
                        sensitivity_sequence,
                        golden_result(sensitivity_sample, CAL_OFFSET),
                        RESULT_QUALITY_DEGRADED,
                        '0',
                        '0',
                        "00",
                        MODE_SPARE_QUALIFYING,
                        "0110",
                        "0000",
                        "0001"
                    );
                end if;
                consume_response(response_ready);
            end loop;

            sensitivity_sample := x"9040";
            sensitivity_sequence := x"9140";
            sensitivity_submit_a(
                "Q sensitivity A restoration while D is suppressed",
                sensitivity_sample,
                sensitivity_sequence,
                false,
                0
            );
            check_response(
                "Q sensitivity A restoration while D is suppressed",
                sensitivity_sequence,
                golden_result(sensitivity_sample, CAL_OFFSET),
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

            persistent_sequence_id := to_unsigned(16#9150#, 16);
            submit_duplex_and_wait_for_response(
                "Q sensitivity initial failed qualification close",
                x"9050",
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
                "Q sensitivity initial failed qualification close",
                std_logic_vector(persistent_sequence_id),
                golden_result(x"9050", CAL_OFFSET),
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

            for qualification_index in 1 to 5 loop
                persistent_sequence_id :=
                    persistent_sequence_id + to_unsigned(1, 16);
                submit_duplex_and_wait_for_response(
                    "Q sensitivity fixed five-success sequence",
                    std_logic_vector(to_unsigned(16#9050# + qualification_index, 16)),
                    std_logic_vector(persistent_sequence_id),
                    false,
                    false,
                    qualification_index = STANDBY_QUALIFY_SAMPLES,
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
                if qualification_index < STANDBY_QUALIFY_SAMPLES then
                    check_response(
                        "Q sensitivity qualification progress",
                        std_logic_vector(persistent_sequence_id),
                        golden_result(
                            std_logic_vector(to_unsigned(16#9050# + qualification_index, 16)),
                            CAL_OFFSET
                        ),
                        RESULT_QUALITY_DEGRADED,
                        '0',
                        '0',
                        "00",
                        MODE_SPARE_QUALIFYING,
                        "0110",
                        "0000",
                        "0001"
                    );
                elsif qualification_index = STANDBY_QUALIFY_SAMPLES then
                    check_response(
                        "Q sensitivity promotion close",
                        std_logic_vector(persistent_sequence_id),
                        golden_result(
                            std_logic_vector(to_unsigned(16#9050# + qualification_index, 16)),
                            CAL_OFFSET
                        ),
                        RESULT_QUALITY_DEGRADED,
                        '1',
                        '0',
                        "00",
                        MODE_TRIPLEX_RECOVERED,
                        "1110",
                        "0000",
                        "0001"
                    );
                else
                    check_response(
                        "Q sensitivity post-promotion close",
                        std_logic_vector(persistent_sequence_id),
                        golden_result(
                            std_logic_vector(to_unsigned(16#9050# + qualification_index, 16)),
                            CAL_OFFSET
                        ),
                        RESULT_QUALITY_NOMINAL,
                        '0',
                        '0',
                        "00",
                        MODE_TRIPLEX_RECOVERED,
                        "1110",
                        "0000",
                        "0001"
                    );
                end if;
                consume_response(response_ready);
            end loop;

            persistent_sequence_id := to_unsigned(16#9160#, 16);
            submit_duplex_and_wait_for_response(
                "Q sensitivity first transaction after promotion",
                x"9060",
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
                "Q sensitivity first transaction after promotion",
                std_logic_vector(persistent_sequence_id),
                golden_result(x"9060", CAL_OFFSET),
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

            if STANDBY_QUALIFY_SAMPLES > 1 then
                sensitivity_reset("Q sensitivity partial-streak reset");
                wait until falling_edge(clk);
                fault_enable_d <= '1';
                fault_type_d <= "10";
                for mismatch_index in 1 to 4 loop
                    sensitivity_sample := std_logic_vector(
                        to_unsigned(16#9200# + mismatch_index, 16)
                    );
                    sensitivity_sequence := std_logic_vector(
                        to_unsigned(16#9300# + mismatch_index, 16)
                    );
                    sensitivity_submit_a(
                        "Q sensitivity partial-streak isolation setup",
                        sensitivity_sample,
                        sensitivity_sequence,
                        true,
                        0
                    );
                    if mismatch_index < MISMATCH_PERSISTENCE then
                        check_response(
                            "Q sensitivity partial-streak pre-threshold",
                            sensitivity_sequence,
                            golden_result(sensitivity_sample, CAL_OFFSET),
                            RESULT_QUALITY_NOMINAL,
                            '1',
                            '1',
                            REPLICA_A_ID,
                            MODE_TRIPLEX_SUSPECT,
                            "0111",
                            "0001",
                            "0000"
                        );
                    elsif mismatch_index = MISMATCH_PERSISTENCE then
                        check_response(
                            "Q sensitivity partial-streak isolation",
                            sensitivity_sequence,
                            golden_result(sensitivity_sample, CAL_OFFSET),
                            RESULT_QUALITY_DEGRADED,
                            '1',
                            '1',
                            REPLICA_A_ID,
                            MODE_DEGRADED_DUPLEX,
                            "0110",
                            "0000",
                            "0001"
                        );
                    else
                        check_response(
                            "Q sensitivity partial-streak blocked by D",
                            sensitivity_sequence,
                            golden_result(sensitivity_sample, CAL_OFFSET),
                            RESULT_QUALITY_DEGRADED,
                            '0',
                            '0',
                            "00",
                            MODE_SPARE_QUALIFYING,
                            "0110",
                            "0000",
                            "0001"
                        );
                    end if;
                    consume_response(response_ready);
                end loop;
                sensitivity_sample := x"9240";
                sensitivity_sequence := x"9340";
                sensitivity_submit_a(
                    "Q sensitivity partial-streak A restoration",
                    sensitivity_sample,
                    sensitivity_sequence,
                    false,
                    0
                );
                check_response(
                    "Q sensitivity partial-streak A restoration",
                    sensitivity_sequence,
                    golden_result(sensitivity_sample, CAL_OFFSET),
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
                for qualification_index in 1 to STANDBY_QUALIFY_SAMPLES - 1 loop
                    persistent_sequence_id :=
                        to_unsigned(16#9350# + qualification_index, 16);
                    submit_duplex_and_wait_for_response(
                        "Q sensitivity partial qualifying prefix",
                        std_logic_vector(to_unsigned(16#9250# + qualification_index, 16)),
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
                        "Q sensitivity partial qualifying prefix",
                        std_logic_vector(persistent_sequence_id),
                        golden_result(
                            std_logic_vector(to_unsigned(16#9250# + qualification_index, 16)),
                            CAL_OFFSET
                        ),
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
                persistent_sequence_id := to_unsigned(16#9360#, 16);
                submit_duplex_and_wait_for_response(
                    "Q sensitivity failed partial streak",
                    x"9260",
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
                    "Q sensitivity failed partial streak",
                    std_logic_vector(persistent_sequence_id),
                    golden_result(x"9260", CAL_OFFSET),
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
                for qualification_index in 1 to 5 loop
                    persistent_sequence_id :=
                        to_unsigned(16#9370# + qualification_index, 16);
                    submit_duplex_and_wait_for_response(
                        "Q sensitivity post-failure fixed success sequence",
                        std_logic_vector(to_unsigned(16#9270# + qualification_index, 16)),
                        std_logic_vector(persistent_sequence_id),
                        false,
                        false,
                        qualification_index = STANDBY_QUALIFY_SAMPLES,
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
                    if qualification_index < STANDBY_QUALIFY_SAMPLES then
                        check_response(
                            "Q sensitivity post-failure progress",
                            std_logic_vector(persistent_sequence_id),
                            golden_result(
                                std_logic_vector(to_unsigned(16#9270# + qualification_index, 16)),
                                CAL_OFFSET
                            ),
                            RESULT_QUALITY_DEGRADED,
                            '0',
                            '0',
                            "00",
                            MODE_SPARE_QUALIFYING,
                            "0110",
                            "0000",
                            "0001"
                        );
                    elsif qualification_index = STANDBY_QUALIFY_SAMPLES then
                        check_response(
                            "Q sensitivity post-failure promotion",
                            std_logic_vector(persistent_sequence_id),
                            golden_result(
                                std_logic_vector(to_unsigned(16#9270# + qualification_index, 16)),
                                CAL_OFFSET
                            ),
                            RESULT_QUALITY_DEGRADED,
                            '1',
                            '0',
                            "00",
                            MODE_TRIPLEX_RECOVERED,
                            "1110",
                            "0000",
                            "0001"
                        );
                    else
                        check_response(
                            "Q sensitivity post-failure recovered",
                            std_logic_vector(persistent_sequence_id),
                            golden_result(
                                std_logic_vector(to_unsigned(16#9270# + qualification_index, 16)),
                                CAL_OFFSET
                            ),
                            RESULT_QUALITY_NOMINAL,
                            '0',
                            '0',
                            "00",
                            MODE_TRIPLEX_RECOVERED,
                            "1110",
                            "0000",
                            "0001"
                        );
                    end if;
                    consume_response(response_ready);
                end loop;
                persistent_sequence_id := to_unsigned(16#9380#, 16);
                submit_duplex_and_wait_for_response(
                    "Q sensitivity first transaction after re-promotion",
                    x"9280",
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
                    "Q sensitivity first transaction after re-promotion",
                    std_logic_vector(persistent_sequence_id),
                    golden_result(x"9280", CAL_OFFSET),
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
            else
                report "Q=1 partial-streak reset scenario is structurally N/A"
                    severity note;
            end if;

            sensitivity_reset("B3 sensitivity final reset");
            report "B3 W/M/Q sensitivity-only deterministic path passed"
                severity note;
        else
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
            "clean transaction restoring after all-different",
            x"2469",
            x"4C02",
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
        assert fault_enable_a = '0' and fault_type_a = "00" and
               data_xor_mask_a = x"0000" and
               sequence_xor_mask_a = x"0000" and delay_cycles_a = 0 and
               fault_enable_b = '0' and fault_type_b = "00" and
               data_xor_mask_b = x"0000" and
               sequence_xor_mask_b = x"0000" and delay_cycles_b = 0 and
               fault_enable_c = '0' and fault_type_c = "00" and
               data_xor_mask_c = x"0000" and
               sequence_xor_mask_c = x"0000" and delay_cycles_c = 0 and
               fault_enable_d = '0' and fault_type_d = "00" and
               data_xor_mask_d = x"0000" and
               sequence_xor_mask_d = x"0000" and delay_cycles_d = 0
            report "normal adapter profiles changed during the restoration transaction"
            severity error;
        check_response(
            "clean transaction restoring after all-different",
            x"4C02",
            golden_result(x"2469", CAL_OFFSET),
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
        wait for 1 ns;

        -- Phase 4.2.7: same-value common-mode corruption is exploratory.
        assert system_mode = MODE_TRIPLEX_NOMINAL and
               active_replica_mask = "0111" and
               suspect_replica_mask = "0000" and
               isolated_replica_mask = "0000" and
               response_valid = '0' and
               response_ready = '0' and
               sample_valid = '0' and
               sample_ready = '1'
            report "same-value common-mode test did not begin from clean triplex"
            severity error;
        wait until falling_edge(clk);
        fault_enable_a <= '1';
        fault_type_a <= "01";
        data_xor_mask_a <= x"0001";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        fault_enable_b <= '1';
        fault_type_b <= "01";
        data_xor_mask_b <= x"0001";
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
        sample_data <= x"246A";
        sample_sequence_id <= x"4C03";
        sample_valid <= '1';
        wait for 1 ns;
        assert request_accept = '1' and sample_ready = '1' and
               fault_enable_a = '1' and fault_type_a = "01" and
               data_xor_mask_a = x"0001" and
               fault_enable_b = '1' and fault_type_b = "01" and
               data_xor_mask_b = x"0001" and
               fault_enable_c = '1' and fault_type_c = "01" and
               data_xor_mask_c = x"0001" and
               fault_enable_d = '0' and fault_type_d = "00"
            report "same-value common-mode profiles were not set before acceptance"
            severity error;

        wait until rising_edge(clk);
        wait for 1 ns;
        assert captured_sample_data = x"246A" and
               captured_sequence_id = x"4C03" and
               sample_ready = '0'
            report "same-value common-mode request was not accepted"
            severity error;
        sample_valid <= '0';
        assert adapter_a_valid = '1' and adapter_b_valid = '1' and
               adapter_c_valid = '1' and
               adapter_a_sequence_id = x"4C03" and
               adapter_b_sequence_id = x"4C03" and
               adapter_c_sequence_id = x"4C03" and
               adapter_a_data = (golden_result(x"246A", CAL_OFFSET) xor x"0001") and
               adapter_b_data = adapter_a_data and
               adapter_c_data = adapter_a_data and
               adapter_a_data /= golden_result(x"246A", CAL_OFFSET) and
               adapter_d_valid = '1' and
               adapter_d_sequence_id = x"4C03" and
               adapter_d_data = golden_result(x"246A", CAL_OFFSET)
            report "same-value common-mode records were not identical and current"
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
            report "timed out waiting for same-value common-mode response"
            severity error;
        check_response(
            "same-value common-mode active corruption",
            x"4C03",
            golden_result(x"246A", CAL_OFFSET) xor x"0001",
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

        fault_enable_a <= '0';
        fault_type_a <= "00";
        data_xor_mask_a <= x"0000";
        sequence_xor_mask_a <= x"0000";
        delay_cycles_a <= 0;
        submit_initial_triplex_b_c_profile_and_wait(
            "clean transaction restoring after common-mode corruption",
            x"246B",
            x"4C04",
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
            "clean transaction restoring after common-mode corruption",
            x"4C04",
            golden_result(x"246B", CAL_OFFSET),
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
        submit_duplex_and_wait_for_response(
            "clean B restoration after missing active B",
            x"7250",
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
            "clean B restoration after missing active B",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"7250", CAL_OFFSET),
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
            "clean B restoration after recovered missing B",
            x"F150",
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
            "clean B restoration after recovered missing B",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"F150", CAL_OFFSET),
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

        persistent_sequence_id :=
            persistent_sequence_id + to_unsigned(1, persistent_sequence_id'length);
        submit_b_profile_and_wait(
            "clean B restoration after recovered stale B",
            x"F250",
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
            "clean B restoration after recovered stale B",
            std_logic_vector(persistent_sequence_id),
            golden_result(x"F250", CAL_OFFSET),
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

        report "AVFT CORE PHASE 1 AND 3.4.3.2-3.4.3.6-B AND PHASE 4.1 ALL-DIFFERENT, PHASE 4.2.7 SAME-VALUE COMMON-MODE, RECOVERED C/D, INITIAL B/C ISOLATION, AND INITIAL D SHADOW MONITORING TESTS PASSED"
            severity note;
        end if;
        simulation_done <= '1';
        wait;
    end process stimulus;
end architecture test;
