library ieee;
use ieee.std_logic_1164.all;
use work.avft_types_pkg.all;

entity avft_core is
    generic (
        LANE_RESPONSE_TIMEOUT_CYCLES : positive := 2;
        MISMATCH_PERSISTENCE         : positive := 2;
        STANDBY_QUALIFY_SAMPLES      : positive := 3
    );
    port (
        clk                : in  std_logic;
        rst_n              : in  std_logic;

        sample_valid       : in  std_logic;
        sample_ready       : out std_logic;
        sample_data        : in  std_logic_vector(15 downto 0);
        sample_sequence_id : in  std_logic_vector(15 downto 0);

        captured_sample_data : out std_logic_vector(15 downto 0);
        captured_sequence_id : out std_logic_vector(15 downto 0);

        replica_a_valid       : in std_logic;
        replica_a_sequence_id : in std_logic_vector(15 downto 0);
        replica_a_data        : in std_logic_vector(15 downto 0);

        replica_b_valid       : in std_logic;
        replica_b_sequence_id : in std_logic_vector(15 downto 0);
        replica_b_data        : in std_logic_vector(15 downto 0);

        replica_c_valid       : in std_logic;
        replica_c_sequence_id : in std_logic_vector(15 downto 0);
        replica_c_data        : in std_logic_vector(15 downto 0);

        replica_d_valid       : in std_logic;
        replica_d_sequence_id : in std_logic_vector(15 downto 0);
        replica_d_data        : in std_logic_vector(15 downto 0);

        response_valid       : out std_logic;
        response_ready       : in  std_logic;
        response_sequence_id : out std_logic_vector(15 downto 0);
        result_valid         : out std_logic;
        result_data          : out std_logic_vector(15 downto 0);
        result_quality       : out result_quality_t;

        diagnostic_event     : out std_logic;
        outlier_id_valid_out : out std_logic;
        outlier_id_out       : out std_logic_vector(1 downto 0);

        system_mode           : out system_mode_t;
        active_replica_mask   : out std_logic_vector(3 downto 0);
        suspect_replica_mask  : out std_logic_vector(3 downto 0);
        isolated_replica_mask : out std_logic_vector(3 downto 0);
        standby_ready         : out std_logic
    );
end entity avft_core;

architecture structural of avft_core is
    signal transaction_pending : std_logic;
    signal collection_active   : std_logic;
    signal transaction_close   : std_logic;
    signal captured_sequence_id_internal : std_logic_vector(15 downto 0);

    -- Shared transaction-scoped validity for the voter and future standby qualifier.
    signal replica_a_valid_for_consumers : std_logic;
    signal replica_b_valid_for_consumers : std_logic;
    signal replica_c_valid_for_consumers : std_logic;
    signal replica_d_valid_for_consumers : std_logic;

    -- Management Unit and voter feedback signals.
    signal active_replica_mask_internal : std_logic_vector(3 downto 0);
    signal agreement_mask_internal      : std_logic_vector(3 downto 0);
    signal system_mode_internal          : system_mode_t;
    signal suspect_replica_mask_internal : std_logic_vector(3 downto 0);
    signal isolated_replica_mask_internal : std_logic_vector(3 downto 0);

    -- Voter diagnostics feed management/monitoring; outlier response fields remain future.
    signal voter_outlier_id_valid : std_logic;
    signal voter_outlier_id       : std_logic_vector(1 downto 0);

    -- Mismatch Monitor look-ahead feeds management and the future Response Supervisor.
    signal isolation_request_internal    : std_logic;
    signal isolation_replica_id_internal : std_logic_vector(1 downto 0);
    signal triplex_transaction_close_internal : std_logic;

    -- Shared with the Management Unit and Standby Qualifier.
    signal qualification_enable_internal : std_logic;

    -- Qualifier look-ahead feeds the Management Unit and future Response Supervisor.
    signal promotion_request_internal : std_logic;

    -- Response Supervisor input record from the Active-Set Voter.
    signal selected_result_valid_internal        : std_logic;
    signal selected_result_sequence_id_internal  : std_logic_vector(15 downto 0);
    signal selected_result_data_internal         : std_logic_vector(15 downto 0);

    -- Shared response-valid indication; also retires the Transaction Controller.
    signal response_valid_from_supervisor : std_logic;
begin
    captured_sequence_id <= captured_sequence_id_internal;
    response_valid <= response_valid_from_supervisor;
    system_mode <= system_mode_internal;
    active_replica_mask <= active_replica_mask_internal;
    suspect_replica_mask <= suspect_replica_mask_internal;
    isolated_replica_mask <= isolated_replica_mask_internal;

    qualification_enable_internal <= '1'
        when system_mode_internal = MODE_DEGRADED_DUPLEX or
             system_mode_internal = MODE_SPARE_QUALIFYING
        else '0';

    triplex_transaction_close_internal <= '1'
        when transaction_close = '1' and
             (system_mode_internal = MODE_TRIPLEX_NOMINAL or
              system_mode_internal = MODE_TRIPLEX_SUSPECT)
        else '0';

    replica_a_valid_for_consumers <= transaction_pending and replica_a_valid;
    replica_b_valid_for_consumers <= transaction_pending and replica_b_valid;
    replica_c_valid_for_consumers <= transaction_pending and replica_c_valid;
    replica_d_valid_for_consumers <= transaction_pending and replica_d_valid;

    transaction_controller_instance : entity work.transaction_controller
        generic map (
            LANE_RESPONSE_TIMEOUT_CYCLES => LANE_RESPONSE_TIMEOUT_CYCLES
        )
        port map (
            clk                  => clk,
            rst_n                => rst_n,
            sample_valid         => sample_valid,
            sample_data          => sample_data,
            sample_sequence_id   => sample_sequence_id,
            response_valid       => response_valid_from_supervisor,
            response_ready       => response_ready,
            sample_ready         => sample_ready,
            captured_sample_data => captured_sample_data,
            captured_sequence_id => captured_sequence_id_internal,
            transaction_pending  => transaction_pending,
            collection_active    => collection_active,
            transaction_close    => transaction_close
        );

    u_active_set_voter : entity work.active_set_voter
        port map (
            expected_sequence_id        => captured_sequence_id_internal,
            active_replica_mask         => active_replica_mask_internal,
            replica_a_valid             => replica_a_valid_for_consumers,
            replica_a_sequence_id       => replica_a_sequence_id,
            replica_a_data              => replica_a_data,
            replica_b_valid             => replica_b_valid_for_consumers,
            replica_b_sequence_id       => replica_b_sequence_id,
            replica_b_data              => replica_b_data,
            replica_c_valid             => replica_c_valid_for_consumers,
            replica_c_sequence_id       => replica_c_sequence_id,
            replica_c_data              => replica_c_data,
            replica_d_valid             => replica_d_valid_for_consumers,
            replica_d_sequence_id       => replica_d_sequence_id,
            replica_d_data              => replica_d_data,
            selected_result_valid       => selected_result_valid_internal,
            selected_result_sequence_id => selected_result_sequence_id_internal,
            selected_result_data        => selected_result_data_internal,
            agreement_mask              => agreement_mask_internal,
            outlier_id_valid            => voter_outlier_id_valid,
            outlier_id                  => voter_outlier_id
        );

    u_mismatch_monitor : entity work.mismatch_monitor
        generic map (
            MISMATCH_PERSISTENCE => MISMATCH_PERSISTENCE
        )
        port map (
            clk                       => clk,
            rst_n                     => rst_n,
            triplex_transaction_close => triplex_transaction_close_internal,
            outlier_id_valid          => voter_outlier_id_valid,
            outlier_id                => voter_outlier_id,
            a_mismatch_count          => open,
            b_mismatch_count          => open,
            c_mismatch_count          => open,
            isolation_request         => isolation_request_internal,
            isolation_replica_id      => isolation_replica_id_internal
        );

    u_standby_qualifier : entity work.standby_qualifier
        generic map (
            STANDBY_QUALIFY_SAMPLES => STANDBY_QUALIFY_SAMPLES
        )
        port map (
            clk                  => clk,
            rst_n                => rst_n,
            transaction_close    => transaction_close,
            qualification_enable => qualification_enable_internal,
            expected_sequence_id => captured_sequence_id_internal,
            active_replica_mask   => active_replica_mask_internal,
            isolated_replica_mask => isolated_replica_mask_internal,
            replica_a_valid       => replica_a_valid_for_consumers,
            replica_a_sequence_id => replica_a_sequence_id,
            replica_a_data        => replica_a_data,
            replica_b_valid       => replica_b_valid_for_consumers,
            replica_b_sequence_id => replica_b_sequence_id,
            replica_b_data        => replica_b_data,
            replica_c_valid       => replica_c_valid_for_consumers,
            replica_c_sequence_id => replica_c_sequence_id,
            replica_c_data        => replica_c_data,
            replica_d_valid       => replica_d_valid_for_consumers,
            replica_d_sequence_id => replica_d_sequence_id,
            replica_d_data        => replica_d_data,
            qualification_count   => open,
            promotion_request    => promotion_request_internal
        );

    u_management_unit : entity work.management_unit
        port map (
            clk                          => clk,
            rst_n                        => rst_n,
            transaction_close            => transaction_close,
            agreement_mask               => agreement_mask_internal,
            outlier_id_valid             => voter_outlier_id_valid,
            outlier_id                   => voter_outlier_id,
            isolation_request            => isolation_request_internal,
            isolation_replica_id         => isolation_replica_id_internal,
            standby_qualification_active => qualification_enable_internal,
            promotion_request            => promotion_request_internal,
            system_mode                  => system_mode_internal,
            active_replica_mask          => active_replica_mask_internal,
            suspect_replica_mask         => suspect_replica_mask_internal,
            isolated_replica_mask        => isolated_replica_mask_internal,
            standby_ready                => standby_ready
        );

    u_response_supervisor : entity work.response_supervisor
        port map (
            clk                          => clk,
            rst_n                        => rst_n,
            transaction_close           => transaction_close,
            transaction_sequence_id     => captured_sequence_id_internal,
            selected_result_valid      => selected_result_valid_internal,
            selected_result_sequence_id => selected_result_sequence_id_internal,
            selected_result_data       => selected_result_data_internal,
            current_system_mode        => system_mode_internal,
            isolation_request          => isolation_request_internal,
            promotion_request          => promotion_request_internal,
            outlier_id_valid           => voter_outlier_id_valid,
            outlier_id                 => voter_outlier_id,
            response_ready             => response_ready,
            response_valid             => response_valid_from_supervisor,
            response_sequence_id       => response_sequence_id,
            result_valid               => result_valid,
            result_data                => result_data,
            result_quality             => result_quality,
            diagnostic_event           => diagnostic_event,
            outlier_id_valid_out       => outlier_id_valid_out,
            outlier_id_out             => outlier_id_out
        );
end architecture structural;
