library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;
use work.avft_types_pkg.all;

entity tb_management_unit is
end entity tb_management_unit;

architecture test of tb_management_unit is
    type management_inputs_t is record
        transaction_close            : std_logic;
        agreement_mask               : std_logic_vector(3 downto 0);
        outlier_id_valid             : std_logic;
        outlier_id                   : std_logic_vector(1 downto 0);
        isolation_request            : std_logic;
        isolation_replica_id         : std_logic_vector(1 downto 0);
        standby_qualification_active : std_logic;
        promotion_request            : std_logic;
    end record management_inputs_t;

    type expected_state_t is record
        mode          : system_mode_t;
        active_mask   : std_logic_vector(3 downto 0);
        suspect_mask  : std_logic_vector(3 downto 0);
        isolated_mask : std_logic_vector(3 downto 0);
        standby_ready : std_logic;
    end record expected_state_t;

    constant NO_INPUTS : management_inputs_t := (
        '0', "0000", '0', REPLICA_A_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant OUTLIER_A_INPUTS : management_inputs_t := (
        '1', "0110", '1', REPLICA_A_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant OUTLIER_B_INPUTS : management_inputs_t := (
        '1', "0101", '1', REPLICA_B_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant OUTLIER_C_INPUTS : management_inputs_t := (
        '1', "0011", '1', REPLICA_C_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant CLEAN_INPUTS : management_inputs_t := (
        '1', "0111", '0', REPLICA_A_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant NO_CONSENSUS_INPUTS : management_inputs_t := (
        '1', "0000", '0', REPLICA_A_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant ISOLATE_A_INPUTS : management_inputs_t := (
        '1', "0110", '1', REPLICA_A_ID, '1', REPLICA_A_ID, '0', '0'
    );
    constant ISOLATE_B_INPUTS : management_inputs_t := (
        '1', "0101", '1', REPLICA_B_ID, '1', REPLICA_B_ID, '0', '0'
    );
    constant ISOLATE_C_INPUTS : management_inputs_t := (
        '1', "0011", '1', REPLICA_C_ID, '1', REPLICA_C_ID, '0', '0'
    );
    constant ISOLATE_D_INPUTS : management_inputs_t := (
        '1', "0000", '0', REPLICA_A_ID, '1', REPLICA_D_ID, '0', '0'
    );
    constant QUALIFY_INPUTS : management_inputs_t := (
        '1', "0000", '0', REPLICA_A_ID, '0', REPLICA_A_ID, '1', '0'
    );
    constant PROMOTION_INPUTS : management_inputs_t := (
        '1', "0000", '0', REPLICA_A_ID, '0', REPLICA_A_ID, '1', '1'
    );
    constant INVALID_PROMOTION_INPUTS : management_inputs_t := (
        '1', "0000", '0', REPLICA_A_ID, '0', REPLICA_A_ID, '1', '1'
    );
    constant CLEAN_BC_INPUTS : management_inputs_t := (
        '1', "0110", '0', REPLICA_A_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant CLEAN_AC_INPUTS : management_inputs_t := (
        '1', "0101", '0', REPLICA_A_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant CLEAN_AB_INPUTS : management_inputs_t := (
        '1', "0011", '0', REPLICA_A_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant RECOVERED_CLEAN_INPUTS : management_inputs_t := (
        '1', "1110", '0', REPLICA_A_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant RECOVERED_NO_CONSENSUS_INPUTS : management_inputs_t := (
        '1', "0000", '0', REPLICA_A_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant RECOVERED_D_OUTLIER_INPUTS : management_inputs_t := (
        '1', "0110", '1', REPLICA_D_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant RECOVERED_C_OUTLIER_INPUTS : management_inputs_t := (
        '1', "1010", '1', REPLICA_C_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant RECOVERED_B_OUTLIER_INPUTS : management_inputs_t := (
        '1', "1100", '1', REPLICA_B_ID, '0', REPLICA_A_ID, '0', '0'
    );
    constant RECOVERED_ISOLATION_INPUTS : management_inputs_t := (
        '1', "1010", '1', REPLICA_C_ID, '1', REPLICA_C_ID, '0', '0'
    );

    constant RESET_STATE : expected_state_t := (
        MODE_INITIALISING, INITIAL_ACTIVE_MASK, "0000", "0000", '0'
    );
    constant NOMINAL_STATE : expected_state_t := (
        MODE_TRIPLEX_NOMINAL, INITIAL_ACTIVE_MASK, "0000", "0000", '0'
    );
    constant SUSPECT_A_STATE : expected_state_t := (
        MODE_TRIPLEX_SUSPECT, INITIAL_ACTIVE_MASK, "0001", "0000", '0'
    );
    constant SUSPECT_B_STATE : expected_state_t := (
        MODE_TRIPLEX_SUSPECT, INITIAL_ACTIVE_MASK, "0010", "0000", '0'
    );
    constant SUSPECT_C_STATE : expected_state_t := (
        MODE_TRIPLEX_SUSPECT, INITIAL_ACTIVE_MASK, "0100", "0000", '0'
    );
    constant DEGRADED_A_STATE : expected_state_t := (
        MODE_DEGRADED_DUPLEX, "0110", "0000", "0001", '0'
    );
    constant DEGRADED_B_STATE : expected_state_t := (
        MODE_DEGRADED_DUPLEX, "0101", "0000", "0010", '0'
    );
    constant DEGRADED_C_STATE : expected_state_t := (
        MODE_DEGRADED_DUPLEX, "0011", "0000", "0100", '0'
    );
    constant QUALIFYING_A_STATE : expected_state_t := (
        MODE_SPARE_QUALIFYING, "0110", "0000", "0001", '0'
    );
    constant RECOVERED_A_STATE : expected_state_t := (
        MODE_TRIPLEX_RECOVERED, "1110", "0000", "0001", '0'
    );

    signal clk : std_logic := '0';
    signal rst_n : std_logic := '0';
    signal controls : management_inputs_t := NO_INPUTS;

    signal system_mode           : std_logic_vector(3 downto 0);
    signal active_replica_mask   : std_logic_vector(3 downto 0);
    signal suspect_replica_mask  : std_logic_vector(3 downto 0);
    signal isolated_replica_mask : std_logic_vector(3 downto 0);
    signal standby_ready         : std_logic;

    procedure check_outputs(
        constant case_name : in string;
        constant expected : in expected_state_t;
        signal actual_mode : in std_logic_vector(3 downto 0);
        signal actual_active_mask : in std_logic_vector(3 downto 0);
        signal actual_suspect_mask : in std_logic_vector(3 downto 0);
        signal actual_isolated_mask : in std_logic_vector(3 downto 0);
        signal actual_standby_ready : in std_logic
    ) is
    begin
        assert actual_mode = expected.mode
            report case_name & ": system_mode expected " &
                   integer'image(to_integer(unsigned(expected.mode))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(actual_mode)))
            severity error;
        assert actual_active_mask = expected.active_mask
            report case_name & ": active_replica_mask expected " &
                   integer'image(to_integer(unsigned(expected.active_mask))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(actual_active_mask)))
            severity error;
        assert actual_suspect_mask = expected.suspect_mask
            report case_name & ": suspect_replica_mask expected " &
                   integer'image(to_integer(unsigned(expected.suspect_mask))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(actual_suspect_mask)))
            severity error;
        assert actual_isolated_mask = expected.isolated_mask
            report case_name & ": isolated_replica_mask expected " &
                   integer'image(to_integer(unsigned(expected.isolated_mask))) &
                   ", actual " &
                   integer'image(to_integer(unsigned(actual_isolated_mask)))
            severity error;
        assert actual_standby_ready = expected.standby_ready
            report case_name & ": standby_ready expected " &
                   std_logic'image(expected.standby_ready) & ", actual " &
                   std_logic'image(actual_standby_ready)
            severity error;
    end procedure check_outputs;

    procedure run_case(
        constant case_name : in string;
        constant new_inputs : in management_inputs_t;
        constant ready_before_edge : in std_logic;
        constant expected_after_edge : in expected_state_t;
        signal clock_signal : in std_logic;
        signal controls_signal : out management_inputs_t
    ) is
    begin
        controls_signal <= new_inputs;
        wait for 1 ns;

        assert standby_ready = ready_before_edge
            report case_name & ": pre-edge standby_ready expected " &
                   std_logic'image(ready_before_edge) & ", actual " &
                   std_logic'image(standby_ready)
            severity error;

        wait until rising_edge(clock_signal);
        wait for 1 ns;
        check_outputs(
            case_name,
            expected_after_edge,
            system_mode,
            active_replica_mask,
            suspect_replica_mask,
            isolated_replica_mask,
            standby_ready
        );
    end procedure run_case;
begin
    dut : entity work.management_unit
        port map (
            clk                          => clk,
            rst_n                        => rst_n,
            transaction_close            => controls.transaction_close,
            agreement_mask               => controls.agreement_mask,
            outlier_id_valid             => controls.outlier_id_valid,
            outlier_id                   => controls.outlier_id,
            isolation_request            => controls.isolation_request,
            isolation_replica_id         => controls.isolation_replica_id,
            standby_qualification_active => controls.standby_qualification_active,
            promotion_request            => controls.promotion_request,
            system_mode                  => system_mode,
            active_replica_mask          => active_replica_mask,
            suspect_replica_mask         => suspect_replica_mask,
            isolated_replica_mask        => isolated_replica_mask,
            standby_ready                => standby_ready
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
        check_outputs(
            "synchronous reset state",
            RESET_STATE,
            system_mode,
            active_replica_mask,
            suspect_replica_mask,
            isolated_replica_mask,
            standby_ready
        );

        rst_n <= '1';
        run_case(
            "initial transition to triplex nominal",
            NO_INPUTS, '0', NOMINAL_STATE, clk, controls
        );
        run_case(
            "A outlier sets A suspect",
            OUTLIER_A_INPUTS, '0', SUSPECT_A_STATE, clk, controls
        );
        run_case(
            "B outlier replaces A suspect",
            OUTLIER_B_INPUTS, '0', SUSPECT_B_STATE, clk, controls
        );
        run_case(
            "C outlier replaces B suspect",
            OUTLIER_C_INPUTS, '0', SUSPECT_C_STATE, clk, controls
        );
        run_case(
            "clean agreement clears suspect",
            CLEAN_INPUTS, '0', NOMINAL_STATE, clk, controls
        );
        run_case(
            "B outlier before no consensus",
            OUTLIER_B_INPUTS, '0', SUSPECT_B_STATE, clk, controls
        );
        run_case(
            "no consensus preserves persistent mode",
            NO_CONSENSUS_INPUTS, '0', SUSPECT_B_STATE, clk, controls
        );
        run_case(
            "clean agreement after no consensus",
            CLEAN_INPUTS, '0', NOMINAL_STATE, clk, controls
        );
        run_case(
            "promotion rejected without isolation",
            INVALID_PROMOTION_INPUTS, '0', NOMINAL_STATE, clk, controls
        );
        run_case(
            "D isolation rejected",
            ISOLATE_D_INPUTS, '0', NOMINAL_STATE, clk, controls
        );

        run_case(
            "A outlier before A isolation",
            OUTLIER_A_INPUTS, '0', SUSPECT_A_STATE, clk, controls
        );
        run_case(
            "A isolation takes priority over suspect update",
            ISOLATE_A_INPUTS, '0', DEGRADED_A_STATE, clk, controls
        );
        run_case(
            "degraded B/C clean agreement",
            CLEAN_BC_INPUTS, '0', DEGRADED_A_STATE, clk, controls
        );
        run_case(
            "degraded B/C no consensus",
            NO_CONSENSUS_INPUTS, '0', DEGRADED_A_STATE, clk, controls
        );
        run_case(
            "repeated isolation rejected in degraded mode",
            ISOLATE_B_INPUTS, '0', DEGRADED_A_STATE, clk, controls
        );
        run_case(
            "standby qualification begins",
            QUALIFY_INPUTS, '0', QUALIFYING_A_STATE, clk, controls
        );
        run_case(
            "promotion look-ahead and same-edge commit",
            PROMOTION_INPUTS, '1', RECOVERED_A_STATE, clk, controls
        );
        run_case(
            "recovered B/C/D clean agreement",
            RECOVERED_CLEAN_INPUTS, '0', RECOVERED_A_STATE, clk, controls
        );
        run_case(
            "recovered B/C/D no consensus",
            RECOVERED_NO_CONSENSUS_INPUTS, '0', RECOVERED_A_STATE, clk, controls
        );
        run_case(
            "recovered D outlier does not isolate",
            RECOVERED_D_OUTLIER_INPUTS, '0', RECOVERED_A_STATE, clk, controls
        );
        run_case(
            "recovered C outlier does not isolate",
            RECOVERED_C_OUTLIER_INPUTS, '0', RECOVERED_A_STATE, clk, controls
        );
        run_case(
            "recovered B outlier does not isolate",
            RECOVERED_B_OUTLIER_INPUTS, '0', RECOVERED_A_STATE, clk, controls
        );
        run_case(
            "recovered isolation request is ignored",
            RECOVERED_ISOLATION_INPUTS, '0', RECOVERED_A_STATE, clk, controls
        );
        run_case(
            "promotion cannot occur twice",
            PROMOTION_INPUTS, '0', RECOVERED_A_STATE, clk, controls
        );

        rst_n <= '0';
        controls <= NO_INPUTS;
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "reset restores initial configuration",
            RESET_STATE,
            system_mode,
            active_replica_mask,
            suspect_replica_mask,
            isolated_replica_mask,
            standby_ready
        );
        rst_n <= '1';
        run_case(
            "nominal state after second reset",
            NO_INPUTS, '0', NOMINAL_STATE, clk, controls
        );
        run_case(
            "B isolation accepted",
            ISOLATE_B_INPUTS, '0', DEGRADED_B_STATE, clk, controls
        );
        run_case(
            "degraded A/C clean agreement",
            CLEAN_AC_INPUTS, '0', DEGRADED_B_STATE, clk, controls
        );
        run_case(
            "degraded A/C no consensus",
            NO_CONSENSUS_INPUTS, '0', DEGRADED_B_STATE, clk, controls
        );

        rst_n <= '0';
        controls <= NO_INPUTS;
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "reset before C isolation test",
            RESET_STATE,
            system_mode,
            active_replica_mask,
            suspect_replica_mask,
            isolated_replica_mask,
            standby_ready
        );
        rst_n <= '1';
        run_case(
            "nominal state before C isolation",
            NO_INPUTS, '0', NOMINAL_STATE, clk, controls
        );
        run_case(
            "C isolation accepted",
            ISOLATE_C_INPUTS, '0', DEGRADED_C_STATE, clk, controls
        );
        run_case(
            "degraded A/B clean agreement",
            CLEAN_AB_INPUTS, '0', DEGRADED_C_STATE, clk, controls
        );
        run_case(
            "degraded A/B no consensus",
            NO_CONSENSUS_INPUTS, '0', DEGRADED_C_STATE, clk, controls
        );

        rst_n <= '0';
        controls <= NO_INPUTS;
        wait until rising_edge(clk);
        wait for 1 ns;
        check_outputs(
            "final reset restores initial configuration",
            RESET_STATE,
            system_mode,
            active_replica_mask,
            suspect_replica_mask,
            isolated_replica_mask,
            standby_ready
        );

        report "MANAGEMENT UNIT TESTS PASSED" severity note;
        wait;
    end process stimulus;
end architecture test;
