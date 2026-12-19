library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity tb_transaction_controller is
    generic (
        G_TEST_TIMEOUT_CYCLES : positive := 2
    );
end entity tb_transaction_controller;

architecture test of tb_transaction_controller is
    type expected_outputs_t is record
        ready           : std_logic;
        sample_data     : std_logic_vector(15 downto 0);
        sequence_id     : std_logic_vector(15 downto 0);
        pending         : std_logic;
        collecting      : std_logic;
        closing         : std_logic;
    end record expected_outputs_t;

    constant ZERO_OUTPUTS : expected_outputs_t := (
        '0', x"0000", x"0000", '0', '0', '0'
    );
    constant IDLE_OUTPUTS : expected_outputs_t := (
        '1', x"0000", x"0000", '0', '0', '0'
    );

    signal clk : std_logic := '0';
    signal rst_n : std_logic := '0';
    signal sample_valid : std_logic := '0';
    signal sample_data : std_logic_vector(15 downto 0) := (others => '0');
    signal sample_sequence_id : std_logic_vector(15 downto 0) := (others => '0');
    signal response_valid : std_logic := '0';
    signal response_ready : std_logic := '0';

    signal sample_ready : std_logic;
    signal captured_sample_data : std_logic_vector(15 downto 0);
    signal captured_sequence_id : std_logic_vector(15 downto 0);
    signal transaction_pending : std_logic;
    signal collection_active : std_logic;
    signal transaction_close : std_logic;

    procedure check_outputs(
        constant test_name : in string;
        constant expected : in expected_outputs_t;
        signal actual_ready : in std_logic;
        signal actual_sample_data : in std_logic_vector(15 downto 0);
        signal actual_sequence_id : in std_logic_vector(15 downto 0);
        signal actual_pending : in std_logic;
        signal actual_collecting : in std_logic;
        signal actual_closing : in std_logic
    ) is
        constant prefix : string :=
            test_name & " (W=" & integer'image(G_TEST_TIMEOUT_CYCLES) & "): ";
    begin
        assert actual_ready = expected.ready
            report prefix & "sample_ready expected " &
                   std_logic'image(expected.ready) & ", actual " &
                   std_logic'image(actual_ready)
            severity error;
        assert actual_sample_data = expected.sample_data
            report prefix & "captured_sample_data expected " &
                   integer'image(to_integer(unsigned(expected.sample_data))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(actual_sample_data)))
            severity error;
        assert actual_sequence_id = expected.sequence_id
            report prefix & "captured_sequence_id expected " &
                   integer'image(to_integer(unsigned(expected.sequence_id))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(actual_sequence_id)))
            severity error;
        assert actual_pending = expected.pending
            report prefix & "transaction_pending expected " &
                   std_logic'image(expected.pending) & ", actual " &
                   std_logic'image(actual_pending)
            severity error;
        assert actual_collecting = expected.collecting
            report prefix & "collection_active expected " &
                   std_logic'image(expected.collecting) & ", actual " &
                   std_logic'image(actual_collecting)
            severity error;
        assert actual_closing = expected.closing
            report prefix & "transaction_close expected " &
                   std_logic'image(expected.closing) & ", actual " &
                   std_logic'image(actual_closing)
            severity error;
    end procedure check_outputs;
begin
    dut : entity work.transaction_controller
        generic map (
            LANE_RESPONSE_TIMEOUT_CYCLES => G_TEST_TIMEOUT_CYCLES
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
        variable expected : expected_outputs_t;
        variable expected_close : std_logic;
    begin
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "synchronous reset",
            ZERO_OUTPUTS,
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );

        wait until falling_edge(clk);
        rst_n <= '1';
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "idle after reset release",
            IDLE_OUTPUTS,
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );

        wait until falling_edge(clk);
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "sample_valid low does not start transaction",
            IDLE_OUTPUTS,
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );

        wait until falling_edge(clk);
        response_valid <= '1';
        response_ready <= '1';
        sample_valid <= '0';
        wait for 1 ns;
        check_outputs(
            "unsolicited response handshake presented in IDLE",
            IDLE_OUTPUTS,
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "unsolicited response handshake does not leave IDLE",
            IDLE_OUTPUTS,
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );

        wait until falling_edge(clk);
        response_valid <= '0';
        response_ready <= '0';
        sample_valid <= '1';
        sample_data <= x"1357";
        sample_sequence_id <= x"2468";
        check_outputs(
            "ready before request acceptance",
            IDLE_OUTPUTS,
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );
        wait until rising_edge(clk);
        wait for 1 ns;

        if G_TEST_TIMEOUT_CYCLES = 1 then
            expected_close := '1';
        else
            expected_close := '0';
        end if;
        expected := (
            '0', x"1357", x"2468", '1', '1', expected_close
        );
        check_outputs(
            "request accepted and captured",
            expected,
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );

        for closing_edge in 1 to G_TEST_TIMEOUT_CYCLES loop
            wait until falling_edge(clk);
            if closing_edge = 1 then
                sample_data <= x"AAAA";
                sample_sequence_id <= x"BBBB";
                response_valid <= '1';
                response_ready <= '1';
            end if;
            sample_valid <= '1';

            if closing_edge = G_TEST_TIMEOUT_CYCLES then
                expected_close := '1';
            else
                expected_close := '0';
            end if;
            expected := (
                '0', x"1357", x"2468", '1', '1', expected_close
            );
            check_outputs(
                "collection state before deadline edge " &
                    integer'image(closing_edge),
                expected,
                sample_ready, captured_sample_data, captured_sequence_id,
                transaction_pending, collection_active, transaction_close
            );

            wait until rising_edge(clk);
            wait for 1 ns;
            if closing_edge = G_TEST_TIMEOUT_CYCLES then
                expected := ('0', x"1357", x"2468", '1', '0', '0');
            else
                if closing_edge = G_TEST_TIMEOUT_CYCLES - 1 then
                    expected_close := '1';
                else
                    expected_close := '0';
                end if;
                expected := (
                    '0', x"1357", x"2468", '1', '1', expected_close
                );
            end if;
            if closing_edge = G_TEST_TIMEOUT_CYCLES then
                check_outputs(
                    "COLLECT-time response handshake ignored at closing edge",
                    expected,
                    sample_ready, captured_sample_data, captured_sequence_id,
                    transaction_pending, collection_active, transaction_close
                );
            else
                check_outputs(
                    "COLLECT remains active despite response handshake at edge " &
                        integer'image(closing_edge),
                    expected,
                    sample_ready, captured_sample_data, captured_sequence_id,
                    transaction_pending, collection_active, transaction_close
                );
            end if;
        end loop;

        wait until falling_edge(clk);
        response_ready <= '1';
        response_valid <= '0';
        sample_valid <= '1';
        sample_data <= x"CAFE";
        sample_sequence_id <= x"FACE";
        wait for 1 ns;
        check_outputs(
            "ready without valid does not retire response",
            ('0', x"1357", x"2468", '1', '0', '0'),
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "response_ready alone is ignored",
            ('0', x"1357", x"2468", '1', '0', '0'),
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );

        wait until falling_edge(clk);
        response_valid <= '1';
        response_ready <= '0';
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "response backpressure holds transaction",
            ('0', x"1357", x"2468", '1', '0', '0'),
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );

        wait until falling_edge(clk);
        response_ready <= '1';
        wait for 1 ns;
        check_outputs(
            "response handshake presented before edge",
            ('0', x"1357", x"2468", '1', '0', '0'),
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "response retires without same-edge request acceptance",
            ('1', x"1357", x"2468", '0', '0', '0'),
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );

        wait until falling_edge(clk);
        sample_data <= x"0F0F";
        sample_sequence_id <= x"F00D";
        wait for 1 ns;
        check_outputs(
            "idle before subsequent request",
            ('1', x"1357", x"2468", '0', '0', '0'),
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );
        wait until rising_edge(clk);
        wait for 1 ns;
        if G_TEST_TIMEOUT_CYCLES = 1 then
            expected_close := '1';
        else
            expected_close := '0';
        end if;
        expected := (
            '0', x"0F0F", x"F00D", '1', '1', expected_close
        );
        check_outputs(
            "subsequent request accepted",
            expected,
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );

        wait until falling_edge(clk);
        rst_n <= '0';
        wait for 1 ns;
        check_outputs(
            "reset suppresses ready and close before reset edge",
            ('0', x"0F0F", x"F00D", '1', '0', '0'),
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "synchronous reset during pending transaction",
            ZERO_OUTPUTS,
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );

        wait until falling_edge(clk);
        sample_valid <= '0';
        rst_n <= '1';
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "idle after pending-transaction reset",
            IDLE_OUTPUTS,
            sample_ready, captured_sample_data, captured_sequence_id,
            transaction_pending, collection_active, transaction_close
        );

        report "TRANSACTION CONTROLLER TESTS PASSED (W=" &
               integer'image(G_TEST_TIMEOUT_CYCLES) & ")" severity note;
        wait;
    end process stimulus;
end architecture test;
