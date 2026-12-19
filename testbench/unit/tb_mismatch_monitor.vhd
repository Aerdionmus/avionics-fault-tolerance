library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_mismatch_monitor is
end entity tb_mismatch_monitor;

architecture test of tb_mismatch_monitor is
    signal clk                       : std_logic := '0';
    signal rst_n                     : std_logic := '0';
    signal triplex_transaction_close : std_logic := '0';
    signal outlier_id_valid          : std_logic := '0';
    signal outlier_id                : std_logic_vector(1 downto 0) := "00";

    signal a_mismatch_count : natural range 0 to 2;
    signal b_mismatch_count : natural range 0 to 2;
    signal c_mismatch_count : natural range 0 to 2;
    signal isolation_request    : std_logic;
    signal isolation_replica_id : std_logic_vector(1 downto 0);

    procedure check_counts(
        constant case_name : in string;
        constant expected_a : in natural;
        constant expected_b : in natural;
        constant expected_c : in natural;
        signal actual_a : in natural;
        signal actual_b : in natural;
        signal actual_c : in natural
    ) is
    begin
        assert actual_a = expected_a
            report case_name & ": A count expected " &
                   integer'image(expected_a) & ", actual " &
                   integer'image(actual_a)
            severity error;
        assert actual_b = expected_b
            report case_name & ": B count expected " &
                   integer'image(expected_b) & ", actual " &
                   integer'image(actual_b)
            severity error;
        assert actual_c = expected_c
            report case_name & ": C count expected " &
                   integer'image(expected_c) & ", actual " &
                   integer'image(actual_c)
            severity error;
    end procedure check_counts;

    procedure close_transaction(
        constant case_name : in string;
        constant diagnostic_valid : in std_logic;
        constant diagnostic_id : in std_logic_vector(1 downto 0);
        constant expected_request : in std_logic;
        constant expected_a : in natural;
        constant expected_b : in natural;
        constant expected_c : in natural;
        signal clock_signal : in std_logic;
        signal close_signal : out std_logic;
        signal diagnostic_valid_signal : out std_logic;
        signal diagnostic_id_signal : out std_logic_vector(1 downto 0);
        signal request_signal : in std_logic;
        signal request_id_signal : in std_logic_vector(1 downto 0);
        signal count_a_signal : in natural;
        signal count_b_signal : in natural;
        signal count_c_signal : in natural
    ) is
        variable expected_request_id : std_logic_vector(1 downto 0);
    begin
        diagnostic_valid_signal <= diagnostic_valid;
        diagnostic_id_signal <= diagnostic_id;
        close_signal <= '1';
        wait for 1 ns;

        assert request_signal = expected_request
            report case_name & ": pre-edge isolation_request expected " &
                   std_logic'image(expected_request) & ", actual " &
                   std_logic'image(request_signal)
            severity error;

        if expected_request = '1' then
            expected_request_id := diagnostic_id;
        else
            expected_request_id := "00";
        end if;
        assert request_id_signal = expected_request_id
            report case_name & ": pre-edge isolation_replica_id expected " &
                   integer'image(to_integer(unsigned(expected_request_id))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(request_id_signal)))
            severity error;

        wait until rising_edge(clock_signal);
        close_signal <= '0';
        wait for 1 ns;

        check_counts(
            case_name,
            expected_a, expected_b, expected_c,
            count_a_signal, count_b_signal, count_c_signal
        );
        assert request_signal = '0'
            report case_name & ": isolation_request must drop after closing edge"
            severity error;
        assert request_id_signal = "00"
            report case_name & ": isolation_replica_id must clear after closing edge"
            severity error;
    end procedure close_transaction;
begin
    dut : entity work.mismatch_monitor
        generic map (
            MISMATCH_PERSISTENCE => 2
        )
        port map (
            clk                       => clk,
            rst_n                     => rst_n,
            triplex_transaction_close => triplex_transaction_close,
            outlier_id_valid          => outlier_id_valid,
            outlier_id                => outlier_id,
            a_mismatch_count          => a_mismatch_count,
            b_mismatch_count          => b_mismatch_count,
            c_mismatch_count          => c_mismatch_count,
            isolation_request         => isolation_request,
            isolation_replica_id      => isolation_replica_id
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
        check_counts(
            "synchronous reset",
            0, 0, 0,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        rst_n <= '1';

        close_transaction(
            "first A outlier",
            '1', "00", '0', 1, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );

        outlier_id_valid <= '1';
        outlier_id <= "00";
        wait until rising_edge(clk);
        wait for 1 ns;
        check_counts(
            "no transaction close holds A count",
            1, 0, 0,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        assert isolation_request = '0'
            report "isolation_request asserted without transaction close"
            severity error;

        close_transaction(
            "second consecutive A outlier threshold",
            '1', "00", '1', 2, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        close_transaction(
            "A counter remains saturated",
            '1', "00", '0', 2, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );

        close_transaction(
            "first B outlier",
            '1', "01", '0', 0, 1, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        close_transaction(
            "second consecutive B outlier threshold",
            '1', "01", '1', 0, 2, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );

        close_transaction(
            "first C outlier",
            '1', "10", '0', 0, 0, 1,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        close_transaction(
            "second consecutive C outlier threshold",
            '1', "10", '1', 0, 0, 2,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );

        close_transaction(
            "A outlier before changing replica",
            '1', "00", '0', 1, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        close_transaction(
            "different B outlier resets A streak",
            '1', "01", '0', 0, 1, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );

        close_transaction(
            "A outlier before clean agreement",
            '1', "00", '0', 1, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        close_transaction(
            "clean agreement clears all counters",
            '0', "00", '0', 0, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );

        close_transaction(
            "A outlier before no-consensus transaction",
            '1', "00", '0', 1, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        close_transaction(
            "no-consensus clears all counters",
            '0', "00", '0', 0, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );

        close_transaction(
            "A outlier before invalid diagnostic",
            '1', "00", '0', 1, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        close_transaction(
            "invalid diagnostic encoding clears counters",
            '1', "11", '0', 0, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );

        close_transaction(
            "accumulate A before reset",
            '1', "00", '0', 1, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        rst_n <= '0';
        wait for 1 ns;
        check_counts(
            "synchronous reset holds state before edge",
            1, 0, 0,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        wait until rising_edge(clk);
        wait for 1 ns;
        check_counts(
            "reset after accumulated mismatches",
            0, 0, 0,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        assert isolation_request = '0'
            report "isolation_request asserted after reset"
            severity error;

        rst_n <= '1';
        close_transaction(
            "first A outlier before reset-time threshold",
            '1', "00", '0', 1, 0, 0,
            clk, triplex_transaction_close, outlier_id_valid, outlier_id,
            isolation_request, isolation_replica_id,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );

        triplex_transaction_close <= '1';
        outlier_id_valid <= '1';
        outlier_id <= "00";
        rst_n <= '0';
        wait for 1 ns;
        assert isolation_request = '0'
            report "isolation_request asserted while reset was active"
            severity error;
        assert isolation_replica_id = "00"
            report "isolation_replica_id must be 00 while reset suppresses request"
            severity error;
        check_counts(
            "reset-time threshold remains synchronous before edge",
            1, 0, 0,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );

        wait until rising_edge(clk);
        triplex_transaction_close <= '0';
        wait for 1 ns;
        check_counts(
            "reset clears counters at reset-time threshold edge",
            0, 0, 0,
            a_mismatch_count, b_mismatch_count, c_mismatch_count
        );
        assert isolation_request = '0'
            report "isolation_request remained asserted after reset edge"
            severity error;
        assert isolation_replica_id = "00"
            report "isolation_replica_id did not clear after reset edge"
            severity error;

        report "MISMATCH MONITOR TESTS PASSED" severity note;
        wait;
    end process stimulus;
end architecture test;
