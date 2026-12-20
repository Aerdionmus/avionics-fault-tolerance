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

    -- Pending Response Supervisor integration: driven by its response_valid output.
    signal response_valid_from_supervisor : std_logic;
begin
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
            captured_sequence_id => captured_sequence_id,
            transaction_pending  => transaction_pending,
            collection_active    => collection_active,
            transaction_close    => transaction_close
        );
end architecture structural;
