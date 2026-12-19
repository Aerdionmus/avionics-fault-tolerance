library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.avft_types_pkg.all;

entity tb_response_supervisor is
end entity tb_response_supervisor;

architecture test of tb_response_supervisor is
    type supervisor_inputs_t is record
        transaction_close           : std_logic;
        transaction_sequence_id     : std_logic_vector(15 downto 0);
        selected_result_valid       : std_logic;
        selected_result_sequence_id : std_logic_vector(15 downto 0);
        selected_result_data        : std_logic_vector(15 downto 0);
        current_system_mode         : system_mode_t;
        isolation_request           : std_logic;
        promotion_request           : std_logic;
        outlier_id_valid            : std_logic;
        outlier_id                  : std_logic_vector(1 downto 0);
        response_ready              : std_logic;
    end record supervisor_inputs_t;

    type expected_response_t is record
        valid            : std_logic;
        sequence_id      : std_logic_vector(15 downto 0);
        result_valid     : std_logic;
        data             : std_logic_vector(15 downto 0);
        quality          : result_quality_t;
        diagnostic_event : std_logic;
        outlier_valid    : std_logic;
        outlier_id       : std_logic_vector(1 downto 0);
    end record expected_response_t;

    function make_inputs(
        close_value : std_logic;
        sequence_value : std_logic_vector(15 downto 0);
        selected_valid_value : std_logic;
        selected_sequence_value : std_logic_vector(15 downto 0);
        selected_data_value : std_logic_vector(15 downto 0);
        mode_value : system_mode_t;
        isolation_value : std_logic;
        promotion_value : std_logic;
        outlier_valid_value : std_logic;
        outlier_value : std_logic_vector(1 downto 0);
        ready_value : std_logic
    ) return supervisor_inputs_t is
        variable value : supervisor_inputs_t;
    begin
        value.transaction_close            := close_value;
        value.transaction_sequence_id      := sequence_value;
        value.selected_result_valid       := selected_valid_value;
        value.selected_result_sequence_id := selected_sequence_value;
        value.selected_result_data        := selected_data_value;
        value.current_system_mode         := mode_value;
        value.isolation_request           := isolation_value;
        value.promotion_request           := promotion_value;
        value.outlier_id_valid            := outlier_valid_value;
        value.outlier_id                  := outlier_value;
        value.response_ready              := ready_value;
        return value;
    end function make_inputs;

    function make_expected(
        response_valid_value : std_logic;
        sequence_value : std_logic_vector(15 downto 0);
        result_valid_value : std_logic;
        data_value : std_logic_vector(15 downto 0);
        quality_value : result_quality_t;
        diagnostic_value : std_logic;
        outlier_valid_value : std_logic;
        outlier_value : std_logic_vector(1 downto 0)
    ) return expected_response_t is
        variable value : expected_response_t;
    begin
        value.valid            := response_valid_value;
        value.sequence_id      := sequence_value;
        value.result_valid     := result_valid_value;
        value.data             := data_value;
        value.quality          := quality_value;
        value.diagnostic_event := diagnostic_value;
        value.outlier_valid    := outlier_valid_value;
        value.outlier_id       := outlier_value;
        return value;
    end function make_expected;

    constant EMPTY_INPUTS : supervisor_inputs_t := make_inputs(
        '0', x"0000", '0', x"0000", x"0000",
        MODE_TRIPLEX_NOMINAL, '0', '0', '0', REPLICA_A_ID, '0'
    );
    constant EMPTY_READY_INPUTS : supervisor_inputs_t := make_inputs(
        '0', x"0000", '0', x"0000", x"0000",
        MODE_TRIPLEX_NOMINAL, '0', '0', '0', REPLICA_A_ID, '1'
    );
    constant NOMINAL_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"0101", '1', x"0101", x"A55A",
        MODE_TRIPLEX_NOMINAL, '0', '0', '0', REPLICA_A_ID, '0'
    );
    constant TRANSIENT_OUTLIER_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"1010", '1', x"1010", x"1111",
        MODE_TRIPLEX_SUSPECT, '0', '0', '1', REPLICA_B_ID, '1'
    );
    constant MTH_OUTLIER_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"2020", '1', x"2020", x"2222",
        MODE_TRIPLEX_SUSPECT, '1', '0', '1', REPLICA_A_ID, '0'
    );
    constant DEGRADED_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"3030", '1', x"3030", x"3333",
        MODE_DEGRADED_DUPLEX, '0', '0', '0', REPLICA_A_ID, '0'
    );
    constant QTH_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"4040", '1', x"4040", x"4444",
        MODE_SPARE_QUALIFYING, '0', '1', '0', REPLICA_A_ID, '0'
    );
    constant NO_CONSENSUS_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"5050", '0', x"5050", x"5555",
        MODE_TRIPLEX_NOMINAL, '0', '0', '0', REPLICA_A_ID, '0'
    );
    constant INVALID_RESULT_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"6060", '0', x"6060", x"6666",
        MODE_TRIPLEX_NOMINAL, '0', '0', '0', REPLICA_D_ID, '0'
    );
    constant STALE_RESULT_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"7070", '1', x"7071", x"7777",
        MODE_TRIPLEX_NOMINAL, '0', '0', '0', REPLICA_A_ID, '0'
    );
    constant INVALID_PRIORITY_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"AB01", '0', x"AB01", x"ABCD",
        MODE_DEGRADED_DUPLEX, '1', '1', '1', REPLICA_C_ID, '0'
    );
    constant MATCHING_RESULT_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"8080", '1', x"8080", x"BEEF",
        MODE_TRIPLEX_NOMINAL, '0', '0', '0', REPLICA_A_ID, '0'
    );
    constant HELD_MUTATION_IDLE_INPUTS : supervisor_inputs_t := make_inputs(
        '0', x"9001", '0', x"9002", x"9003",
        MODE_TRIPLEX_RECOVERED, '1', '1', '1', REPLICA_C_ID, '0'
    );
    constant HELD_MUTATION_CLOSE_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"A001", '1', x"A002", x"A003",
        MODE_SPARE_QUALIFYING, '1', '1', '1', REPLICA_D_ID, '0'
    );
    constant RETIRE_WITH_CLOSE_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"9999", '1', x"9999", x"9999",
        MODE_DEGRADED_DUPLEX, '1', '1', '1', REPLICA_D_ID, '1'
    );
    constant RETIRE_INPUTS : supervisor_inputs_t := make_inputs(
        '0', x"0000", '0', x"0000", x"0000",
        MODE_TRIPLEX_NOMINAL, '0', '0', '0', REPLICA_A_ID, '1'
    );
    constant NEXT_TRANSACTION_INPUTS : supervisor_inputs_t := make_inputs(
        '1', x"D00D", '1', x"D00D", x"C0DE",
        MODE_TRIPLEX_NOMINAL, '0', '0', '0', REPLICA_A_ID, '0'
    );

    constant NO_RESPONSE : expected_response_t := make_expected(
        '0', x"0000", '0', x"0000", RESULT_QUALITY_NOMINAL, '0', '0', "00"
    );
    constant NOMINAL_RESPONSE : expected_response_t := make_expected(
        '1', x"0101", '1', x"A55A", RESULT_QUALITY_NOMINAL, '0', '0', "00"
    );
    constant TRANSIENT_OUTLIER_RESPONSE : expected_response_t := make_expected(
        '1', x"1010", '1', x"1111", RESULT_QUALITY_NOMINAL, '1', '1', REPLICA_B_ID
    );
    constant MTH_OUTLIER_RESPONSE : expected_response_t := make_expected(
        '1', x"2020", '1', x"2222", RESULT_QUALITY_DEGRADED, '1', '1', REPLICA_A_ID
    );
    constant DEGRADED_RESPONSE : expected_response_t := make_expected(
        '1', x"3030", '1', x"3333", RESULT_QUALITY_DEGRADED, '0', '0', "00"
    );
    constant QTH_RESPONSE : expected_response_t := make_expected(
        '1', x"4040", '1', x"4444", RESULT_QUALITY_DEGRADED, '1', '0', "00"
    );
    constant NO_CONSENSUS_RESPONSE : expected_response_t := make_expected(
        '1', x"5050", '0', x"0000", RESULT_QUALITY_INVALID, '1', '0', "00"
    );
    constant INVALID_RESULT_RESPONSE : expected_response_t := make_expected(
        '1', x"6060", '0', x"0000", RESULT_QUALITY_INVALID, '1', '0', "00"
    );
    constant STALE_RESULT_RESPONSE : expected_response_t := make_expected(
        '1', x"7070", '0', x"0000", RESULT_QUALITY_INVALID, '1', '0', "00"
    );
    constant INVALID_PRIORITY_RESPONSE : expected_response_t := make_expected(
        '1', x"AB01", '0', x"0000", RESULT_QUALITY_INVALID, '1', '1', REPLICA_C_ID
    );
    constant MATCHING_RESULT_RESPONSE : expected_response_t := make_expected(
        '1', x"8080", '1', x"BEEF", RESULT_QUALITY_NOMINAL, '0', '0', "00"
    );
    constant NEXT_TRANSACTION_RESPONSE : expected_response_t := make_expected(
        '1', x"D00D", '1', x"C0DE", RESULT_QUALITY_NOMINAL, '0', '0', "00"
    );

    signal clk : std_logic := '0';
    signal rst_n : std_logic := '0';
    signal inputs : supervisor_inputs_t := EMPTY_INPUTS;

    signal response_valid       : std_logic;
    signal response_sequence_id : std_logic_vector(15 downto 0);
    signal result_valid         : std_logic;
    signal result_data          : std_logic_vector(15 downto 0);
    signal result_quality       : result_quality_t;
    signal diagnostic_event     : std_logic;
    signal outlier_id_valid_out : std_logic;
    signal outlier_id_out       : std_logic_vector(1 downto 0);

    procedure check_outputs(
        constant test_name : in string;
        constant expected : in expected_response_t
    ) is
    begin
        assert response_valid = expected.valid
            report test_name & ": response_valid expected " &
                   std_logic'image(expected.valid) & ", actual " &
                   std_logic'image(response_valid)
            severity error;
        assert response_sequence_id = expected.sequence_id
            report test_name & ": response_sequence_id expected " &
                   integer'image(to_integer(unsigned(expected.sequence_id))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(response_sequence_id)))
            severity error;
        assert result_valid = expected.result_valid
            report test_name & ": result_valid expected " &
                   std_logic'image(expected.result_valid) & ", actual " &
                   std_logic'image(result_valid)
            severity error;
        assert result_data = expected.data
            report test_name & ": result_data expected " &
                   integer'image(to_integer(unsigned(expected.data))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(result_data)))
            severity error;
        assert result_quality = expected.quality
            report test_name & ": result_quality expected " &
                   integer'image(to_integer(unsigned(expected.quality))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(result_quality)))
            severity error;
        assert diagnostic_event = expected.diagnostic_event
            report test_name & ": diagnostic_event expected " &
                   std_logic'image(expected.diagnostic_event) & ", actual " &
                   std_logic'image(diagnostic_event)
            severity error;
        assert outlier_id_valid_out = expected.outlier_valid
            report test_name & ": outlier_id_valid_out expected " &
                   std_logic'image(expected.outlier_valid) & ", actual " &
                   std_logic'image(outlier_id_valid_out)
            severity error;
        assert outlier_id_out = expected.outlier_id
            report test_name & ": outlier_id_out expected " &
                   integer'image(to_integer(unsigned(expected.outlier_id))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(outlier_id_out)))
            severity error;
    end procedure check_outputs;

    procedure capture_response(
        constant test_name : in string;
        constant transaction_inputs : in supervisor_inputs_t;
        constant expected : in expected_response_t;
        signal clock_signal : in std_logic;
        signal inputs_signal : out supervisor_inputs_t
    ) is
    begin
        wait until falling_edge(clock_signal);
        inputs_signal <= transaction_inputs;
        wait until rising_edge(clock_signal);
        wait for 1 ns;
        check_outputs(test_name, expected);
    end procedure capture_response;

    procedure hold_response(
        constant test_name : in string;
        constant mutation_one : in supervisor_inputs_t;
        constant mutation_two : in supervisor_inputs_t;
        constant expected : in expected_response_t;
        signal clock_signal : in std_logic;
        signal inputs_signal : out supervisor_inputs_t
    ) is
    begin
        wait until falling_edge(clock_signal);
        inputs_signal <= mutation_one;
        wait for 1 ns;
        check_outputs(test_name & " before changed-input edge 1", expected);
        wait until rising_edge(clock_signal);
        wait for 1 ns;
        check_outputs(test_name & " after changed-input edge 1", expected);

        wait until falling_edge(clock_signal);
        inputs_signal <= mutation_two;
        wait for 1 ns;
        check_outputs(test_name & " before changed-input edge 2", expected);
        wait until rising_edge(clock_signal);
        wait for 1 ns;
        check_outputs(test_name & " after changed-input edge 2", expected);
    end procedure hold_response;

    procedure retire_response(
        constant test_name : in string;
        constant retirement_inputs : in supervisor_inputs_t;
        constant held_response : in expected_response_t;
        signal clock_signal : in std_logic;
        signal inputs_signal : out supervisor_inputs_t
    ) is
        variable retired_response : expected_response_t;
    begin
        wait until falling_edge(clock_signal);
        inputs_signal <= retirement_inputs;
        wait for 1 ns;
        check_outputs(test_name & " before handshake edge", held_response);

        wait until rising_edge(clock_signal);
        wait for 1 ns;
        retired_response := held_response;
        retired_response.valid := '0';
        check_outputs(test_name & " after handshake edge", retired_response);
    end procedure retire_response;
begin
    dut : entity work.response_supervisor
        port map (
            clk                          => clk,
            rst_n                        => rst_n,
            transaction_close           => inputs.transaction_close,
            transaction_sequence_id     => inputs.transaction_sequence_id,
            selected_result_valid       => inputs.selected_result_valid,
            selected_result_sequence_id => inputs.selected_result_sequence_id,
            selected_result_data        => inputs.selected_result_data,
            current_system_mode         => inputs.current_system_mode,
            isolation_request           => inputs.isolation_request,
            promotion_request           => inputs.promotion_request,
            outlier_id_valid            => inputs.outlier_id_valid,
            outlier_id                  => inputs.outlier_id,
            response_ready              => inputs.response_ready,
            response_valid              => response_valid,
            response_sequence_id        => response_sequence_id,
            result_valid                => result_valid,
            result_data                 => result_data,
            result_quality              => result_quality,
            diagnostic_event            => diagnostic_event,
            outlier_id_valid_out        => outlier_id_valid_out,
            outlier_id_out              => outlier_id_out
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
        variable reset_cleared_response : expected_response_t;
    begin
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs("synchronous reset", NO_RESPONSE);

        wait until falling_edge(clk);
        rst_n <= '1';
        inputs <= EMPTY_READY_INPUTS;
        wait for 1 ns;
        check_outputs("response_ready alone in EMPTY", NO_RESPONSE);
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs("response_ready alone creates no response", NO_RESPONSE);

        capture_response(
            "nominal three-way result",
            NOMINAL_INPUTS,
            NOMINAL_RESPONSE,
            clk, inputs
        );
        retire_response(
            "retire nominal response",
            RETIRE_INPUTS,
            NOMINAL_RESPONSE,
            clk, inputs
        );

        capture_response(
            "transient outlier remains nominal",
            TRANSIENT_OUTLIER_INPUTS,
            TRANSIENT_OUTLIER_RESPONSE,
            clk, inputs
        );
        hold_response(
            "outlier response stable under backpressure",
            HELD_MUTATION_IDLE_INPUTS,
            HELD_MUTATION_CLOSE_INPUTS,
            TRANSIENT_OUTLIER_RESPONSE,
            clk, inputs
        );
        retire_response(
            "held transaction_close ignored on retirement edge",
            RETIRE_WITH_CLOSE_INPUTS,
            TRANSIENT_OUTLIER_RESPONSE,
            clk, inputs
        );

        capture_response(
            "next transaction closes normally",
            NEXT_TRANSACTION_INPUTS,
            NEXT_TRANSACTION_RESPONSE,
            clk, inputs
        );
        retire_response(
            "retire subsequent transaction",
            RETIRE_INPUTS,
            NEXT_TRANSACTION_RESPONSE,
            clk, inputs
        );

        capture_response(
            "M-th outlier transaction is degraded",
            MTH_OUTLIER_INPUTS,
            MTH_OUTLIER_RESPONSE,
            clk, inputs
        );
        retire_response(
            "retire M-th outlier response",
            RETIRE_INPUTS,
            MTH_OUTLIER_RESPONSE,
            clk, inputs
        );

        capture_response(
            "ordinary degraded-duplex result",
            DEGRADED_INPUTS,
            DEGRADED_RESPONSE,
            clk, inputs
        );
        retire_response(
            "retire degraded response",
            RETIRE_INPUTS,
            DEGRADED_RESPONSE,
            clk, inputs
        );

        capture_response(
            "Q-th qualification transaction is degraded",
            QTH_INPUTS,
            QTH_RESPONSE,
            clk, inputs
        );
        retire_response(
            "retire Q-th response",
            RETIRE_INPUTS,
            QTH_RESPONSE,
            clk, inputs
        );

        capture_response(
            "no-consensus transaction still completes",
            NO_CONSENSUS_INPUTS,
            NO_CONSENSUS_RESPONSE,
            clk, inputs
        );
        retire_response(
            "retire no-consensus response",
            RETIRE_INPUTS,
            NO_CONSENSUS_RESPONSE,
            clk, inputs
        );

        capture_response(
            "invalid selected result creates response",
            INVALID_RESULT_INPUTS,
            INVALID_RESULT_RESPONSE,
            clk, inputs
        );
        retire_response(
            "retire invalid-result response",
            RETIRE_INPUTS,
            INVALID_RESULT_RESPONSE,
            clk, inputs
        );

        capture_response(
            "stale selected sequence is rejected",
            STALE_RESULT_INPUTS,
            STALE_RESULT_RESPONSE,
            clk, inputs
        );
        retire_response(
            "retire stale-result response",
            RETIRE_INPUTS,
            STALE_RESULT_RESPONSE,
            clk, inputs
        );

        capture_response(
            "invalid quality has highest priority",
            INVALID_PRIORITY_INPUTS,
            INVALID_PRIORITY_RESPONSE,
            clk, inputs
        );
        retire_response(
            "retire invalid-priority response",
            RETIRE_INPUTS,
            INVALID_PRIORITY_RESPONSE,
            clk, inputs
        );

        capture_response(
            "matching selected sequence captures data",
            MATCHING_RESULT_INPUTS,
            MATCHING_RESULT_RESPONSE,
            clk, inputs
        );

        wait until falling_edge(clk);
        inputs <= HELD_MUTATION_CLOSE_INPUTS;
        wait for 1 ns;
        check_outputs("held response before reset edge", MATCHING_RESULT_RESPONSE);
        rst_n <= '0';
        wait until rising_edge(clk);
        wait for 1 ns;
        reset_cleared_response := NO_RESPONSE;
        check_outputs("reset clears held response", reset_cleared_response);

        report "RESPONSE SUPERVISOR TESTS PASSED" severity note;
        wait;
    end process stimulus;
end architecture test;
