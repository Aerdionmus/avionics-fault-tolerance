library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_standby_qualifier is
end entity tb_standby_qualifier;

architecture test of tb_standby_qualifier is
    constant TEST_SEQUENCE_ID : std_logic_vector(15 downto 0) := x"4A2D";
    constant TEST_DATA        : std_logic_vector(15 downto 0) := x"5AC3";

    type replica_record_t is record
        valid       : std_logic;
        sequence_id : std_logic_vector(15 downto 0);
        data        : std_logic_vector(15 downto 0);
    end record replica_record_t;

    type qualifier_inputs_t is record
        transaction_close    : std_logic;
        qualification_enable : std_logic;
        expected_sequence_id : std_logic_vector(15 downto 0);
        active_replica_mask   : std_logic_vector(3 downto 0);
        isolated_replica_mask : std_logic_vector(3 downto 0);
        replica_a : replica_record_t;
        replica_b : replica_record_t;
        replica_c : replica_record_t;
        replica_d : replica_record_t;
    end record qualifier_inputs_t;

    constant GOOD_RECORD : replica_record_t := (
        '1', TEST_SEQUENCE_ID, TEST_DATA
    );
    constant INVALID_RECORD : replica_record_t := (
        '0', TEST_SEQUENCE_ID, TEST_DATA
    );
    constant UNKNOWN_VALID_RECORD : replica_record_t := (
        'X', TEST_SEQUENCE_ID, TEST_DATA
    );
    constant STALE_RECORD : replica_record_t := (
        '1', x"4A2E", TEST_DATA
    );
    constant MISMATCHING_RECORD : replica_record_t := (
        '1', TEST_SEQUENCE_ID, x"DEAD"
    );

    constant NO_INPUTS : qualifier_inputs_t := (
        '0', '0', TEST_SEQUENCE_ID, "0111", "0000",
        INVALID_RECORD, INVALID_RECORD, INVALID_RECORD, INVALID_RECORD
    );
    constant DISABLED_A_ISOLATED_INPUTS : qualifier_inputs_t := (
        '1', '0', TEST_SEQUENCE_ID, "0110", "0001",
        INVALID_RECORD, GOOD_RECORD, GOOD_RECORD, GOOD_RECORD
    );
    constant ENABLED_SHADOW_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0111", "0000",
        GOOD_RECORD, GOOD_RECORD, GOOD_RECORD, GOOD_RECORD
    );

    constant GOOD_A_ISOLATED_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0110", "0001",
        INVALID_RECORD, GOOD_RECORD, GOOD_RECORD, GOOD_RECORD
    );
    constant GOOD_B_ISOLATED_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0101", "0010",
        GOOD_RECORD, INVALID_RECORD, GOOD_RECORD, GOOD_RECORD
    );
    constant GOOD_C_ISOLATED_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0011", "0100",
        GOOD_RECORD, GOOD_RECORD, INVALID_RECORD, GOOD_RECORD
    );

    constant MISSING_D_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0110", "0001",
        INVALID_RECORD, GOOD_RECORD, GOOD_RECORD, INVALID_RECORD
    );
    constant INVALID_D_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0110", "0001",
        INVALID_RECORD, GOOD_RECORD, GOOD_RECORD, UNKNOWN_VALID_RECORD
    );
    constant STALE_D_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0110", "0001",
        INVALID_RECORD, GOOD_RECORD, GOOD_RECORD, STALE_RECORD
    );
    constant MISMATCHING_D_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0110", "0001",
        INVALID_RECORD, GOOD_RECORD, GOOD_RECORD, MISMATCHING_RECORD
    );
    constant DISAGREEING_ACTIVE_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0110", "0001",
        INVALID_RECORD,
        ('1', TEST_SEQUENCE_ID, x"CAFE"),
        GOOD_RECORD,
        GOOD_RECORD
    );
    constant MISSING_ACTIVE_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0110", "0001",
        INVALID_RECORD, INVALID_RECORD, GOOD_RECORD, GOOD_RECORD
    );
    constant INVALID_SHADOW_MASK_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0111", "0000",
        GOOD_RECORD, GOOD_RECORD, GOOD_RECORD, GOOD_RECORD
    );
    constant D_ALREADY_ACTIVE_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "1110", "0001",
        INVALID_RECORD, GOOD_RECORD, GOOD_RECORD, GOOD_RECORD
    );
    constant MASKS_DO_NOT_MATCH_INPUTS : qualifier_inputs_t := (
        '1', '1', TEST_SEQUENCE_ID, "0110", "0010",
        INVALID_RECORD, GOOD_RECORD, GOOD_RECORD, GOOD_RECORD
    );
    constant A_ISOLATED_AFTER_CLOSE_BAD_D : qualifier_inputs_t := (
        '0', '1', TEST_SEQUENCE_ID, "0110", "0001",
        INVALID_RECORD, GOOD_RECORD, GOOD_RECORD, MISMATCHING_RECORD
    );
    constant A_ISOLATED_IDLE_INPUTS : qualifier_inputs_t := (
        '0', '1', TEST_SEQUENCE_ID, "0110", "0001",
        INVALID_RECORD, GOOD_RECORD, GOOD_RECORD, GOOD_RECORD
    );
    constant C_ISOLATED_IDLE_INPUTS : qualifier_inputs_t := (
        '0', '1', TEST_SEQUENCE_ID, "0011", "0100",
        GOOD_RECORD, GOOD_RECORD, INVALID_RECORD, GOOD_RECORD
    );

    signal clk : std_logic := '0';
    signal rst_n : std_logic := '0';
    signal inputs : qualifier_inputs_t := NO_INPUTS;

    signal qualification_count : natural range 0 to 3;
    signal promotion_request   : std_logic;

    procedure run_transaction(
        constant case_name : in string;
        constant transaction_inputs : in qualifier_inputs_t;
        constant expected_count_before : in natural;
        constant expected_request_before : in std_logic;
        constant expected_count_after : in natural;
        constant inputs_after_edge : in qualifier_inputs_t;
        signal clock_signal : in std_logic;
        signal inputs_signal : out qualifier_inputs_t;
        signal count_signal : in natural;
        signal request_signal : in std_logic
    ) is
    begin
        inputs_signal <= transaction_inputs;
        wait for 1 ns;

        assert count_signal = expected_count_before
            report case_name & ": count before edge expected " &
                   integer'image(expected_count_before) & ", actual " &
                   integer'image(count_signal)
            severity error;
        assert request_signal = expected_request_before
            report case_name & ": pre-edge promotion_request expected " &
                   std_logic'image(expected_request_before) & ", actual " &
                   std_logic'image(request_signal)
            severity error;

        wait until rising_edge(clock_signal);
        inputs_signal <= inputs_after_edge;
        wait for 1 ns;

        assert count_signal = expected_count_after
            report case_name & ": count after edge expected " &
                   integer'image(expected_count_after) & ", actual " &
                   integer'image(count_signal)
            severity error;
        assert request_signal = '0'
            report case_name & ": promotion_request must clear after transaction close"
            severity error;
    end procedure run_transaction;
begin
    dut : entity work.standby_qualifier
        generic map (
            STANDBY_QUALIFY_SAMPLES => 3
        )
        port map (
            clk                  => clk,
            rst_n                => rst_n,
            transaction_close    => inputs.transaction_close,
            qualification_enable => inputs.qualification_enable,
            expected_sequence_id => inputs.expected_sequence_id,
            active_replica_mask   => inputs.active_replica_mask,
            isolated_replica_mask => inputs.isolated_replica_mask,
            replica_a_valid       => inputs.replica_a.valid,
            replica_a_sequence_id => inputs.replica_a.sequence_id,
            replica_a_data        => inputs.replica_a.data,
            replica_b_valid       => inputs.replica_b.valid,
            replica_b_sequence_id => inputs.replica_b.sequence_id,
            replica_b_data        => inputs.replica_b.data,
            replica_c_valid       => inputs.replica_c.valid,
            replica_c_sequence_id => inputs.replica_c.sequence_id,
            replica_c_data        => inputs.replica_c.data,
            replica_d_valid       => inputs.replica_d.valid,
            replica_d_sequence_id => inputs.replica_d.sequence_id,
            replica_d_data        => inputs.replica_d.data,
            qualification_count   => qualification_count,
            promotion_request     => promotion_request
        );

    clock_generation : process
    begin
        wait for 5 ns;
        loop
            clk <= '1';
            wait for 5 ns;
            clk <= '0';
            wait for 5 ns;
        end loop;
    end process clock_generation;

    stimulus : process
    begin
        wait until rising_edge(clk);
        wait for 1 ns;
        assert qualification_count = 0
            report "synchronous reset did not clear qualification_count"
            severity error;
        assert promotion_request = '0'
            report "promotion_request asserted during reset"
            severity error;
        rst_n <= '1';

        run_transaction(
            "qualification disabled",
            DISABLED_A_ISOLATED_INPUTS,
            0, '0', 0, NO_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "pre-isolation shadow monitoring",
            ENABLED_SHADOW_INPUTS,
            0, '0', 0, NO_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );

        run_transaction(
            "A-isolated qualifying sample 1",
            GOOD_A_ISOLATED_INPUTS,
            0, '0', 1, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "A-isolated qualifying sample 2",
            GOOD_A_ISOLATED_INPUTS,
            1, '0', 2, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "Q-th look-ahead before closing edge",
            GOOD_A_ISOLATED_INPUTS,
            2, '1', 3, A_ISOLATED_AFTER_CLOSE_BAD_D,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "counter saturates at Q",
            GOOD_A_ISOLATED_INPUTS,
            3, '0', 3, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "counter holds without transaction close",
            A_ISOLATED_IDLE_INPUTS,
            3, '0', 3, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );

        run_transaction(
            "disabled qualification clears saturated count",
            DISABLED_A_ISOLATED_INPUTS,
            3, '0', 0, NO_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "seed before missing D record",
            GOOD_A_ISOLATED_INPUTS,
            0, '0', 1, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "missing D record resets count",
            MISSING_D_INPUTS,
            1, '0', 0, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "seed before invalid D record",
            GOOD_A_ISOLATED_INPUTS,
            0, '0', 1, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "invalid D valid signal resets count",
            INVALID_D_INPUTS,
            1, '0', 0, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "seed before stale D record",
            GOOD_A_ISOLATED_INPUTS,
            0, '0', 1, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "stale D sequence resets count",
            STALE_D_INPUTS,
            1, '0', 0, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "seed before D data mismatch",
            GOOD_A_ISOLATED_INPUTS,
            0, '0', 1, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "D data mismatch resets count",
            MISMATCHING_D_INPUTS,
            1, '0', 0, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "seed before active disagreement",
            GOOD_A_ISOLATED_INPUTS,
            0, '0', 1, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "surviving active data disagreement resets count",
            DISAGREEING_ACTIVE_INPUTS,
            1, '0', 0, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "seed before missing active record",
            GOOD_A_ISOLATED_INPUTS,
            0, '0', 1, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "missing active record resets count",
            MISSING_ACTIVE_INPUTS,
            1, '0', 0, A_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );

        run_transaction(
            "invalid shadow mask fails qualification",
            INVALID_SHADOW_MASK_INPUTS,
            0, '0', 0, NO_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "D-active mask fails qualification",
            D_ALREADY_ACTIVE_INPUTS,
            0, '0', 0, NO_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "mismatched active/isolation masks fail",
            MASKS_DO_NOT_MATCH_INPUTS,
            0, '0', 0, NO_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );

        run_transaction(
            "B-isolated configuration qualifies",
            GOOD_B_ISOLATED_INPUTS,
            0, '0', 1, NO_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "qualification disable clears count",
            DISABLED_A_ISOLATED_INPUTS,
            1, '0', 0, NO_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        run_transaction(
            "C-isolated configuration qualifies",
            GOOD_C_ISOLATED_INPUTS,
            0, '0', 1, C_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );

        run_transaction(
            "accumulate before synchronous reset",
            GOOD_C_ISOLATED_INPUTS,
            1, '0', 2, C_ISOLATED_IDLE_INPUTS,
            clk, inputs, qualification_count, promotion_request
        );
        inputs <= GOOD_C_ISOLATED_INPUTS;
        rst_n <= '0';
        wait for 1 ns;
        assert qualification_count = 2
            report "synchronous reset cleared count before rising edge"
            severity error;
        assert promotion_request = '0'
            report "promotion_request was not suppressed during reset"
            severity error;
        wait until rising_edge(clk);
        inputs <= C_ISOLATED_IDLE_INPUTS;
        wait for 1 ns;
        assert qualification_count = 0
            report "synchronous reset did not clear accumulated count"
            severity error;
        assert promotion_request = '0'
            report "promotion_request remained asserted after reset"
            severity error;

        report "STANDBY QUALIFIER TESTS PASSED" severity note;
        wait;
    end process stimulus;
end architecture test;
