library ieee;
use ieee.std_logic_1164.all;

entity consensus_unit is
    port (
        expected_sequence_id : in  std_logic_vector(15 downto 0);

        replica_a_valid       : in  std_logic;
        replica_a_sequence_id : in  std_logic_vector(15 downto 0);
        replica_a_data        : in  std_logic_vector(15 downto 0);

        replica_b_valid       : in  std_logic;
        replica_b_sequence_id : in  std_logic_vector(15 downto 0);
        replica_b_data        : in  std_logic_vector(15 downto 0);

        replica_c_valid       : in  std_logic;
        replica_c_sequence_id : in  std_logic_vector(15 downto 0);
        replica_c_data        : in  std_logic_vector(15 downto 0);

        consensus_valid       : out std_logic;
        consensus_sequence_id : out std_logic_vector(15 downto 0);
        consensus_data        : out std_logic_vector(15 downto 0);
        consensus_mask        : out std_logic_vector(2 downto 0);

        outlier_id_valid      : out std_logic;
        outlier_id            : out std_logic_vector(1 downto 0)
    );
end entity consensus_unit;

architecture combinational of consensus_unit is
begin
    process (
        expected_sequence_id,
        replica_a_valid, replica_a_sequence_id, replica_a_data,
        replica_b_valid, replica_b_sequence_id, replica_b_data,
        replica_c_valid, replica_c_sequence_id, replica_c_data
    )
        variable eligible_a : boolean;
        variable eligible_b : boolean;
        variable eligible_c : boolean;
        variable match_ab   : boolean;
        variable match_ac   : boolean;
        variable match_bc   : boolean;
        variable match_abc  : boolean;
    begin
        eligible_a := replica_a_valid = '1' and
                      replica_a_sequence_id = expected_sequence_id;
        eligible_b := replica_b_valid = '1' and
                      replica_b_sequence_id = expected_sequence_id;
        eligible_c := replica_c_valid = '1' and
                      replica_c_sequence_id = expected_sequence_id;

        match_ab := eligible_a and eligible_b and
                    replica_a_sequence_id = replica_b_sequence_id and
                    replica_a_data = replica_b_data;
        match_ac := eligible_a and eligible_c and
                    replica_a_sequence_id = replica_c_sequence_id and
                    replica_a_data = replica_c_data;
        match_bc := eligible_b and eligible_c and
                    replica_b_sequence_id = replica_c_sequence_id and
                    replica_b_data = replica_c_data;
        match_abc := match_ab and eligible_c and
                     replica_a_sequence_id = replica_c_sequence_id and
                     replica_a_data = replica_c_data;

        consensus_valid       <= '0';
        consensus_sequence_id <= (others => '0');
        consensus_data        <= (others => '0');
        consensus_mask        <= "000";
        outlier_id_valid      <= '0';
        outlier_id            <= "00";

        if match_abc then
            consensus_valid       <= '1';
            consensus_sequence_id <= expected_sequence_id;
            consensus_data        <= replica_a_data;
            consensus_mask        <= "111";
        elsif match_ab then
            consensus_valid       <= '1';
            consensus_sequence_id <= expected_sequence_id;
            consensus_data        <= replica_a_data;
            consensus_mask        <= "011";
            outlier_id_valid      <= '1';
            outlier_id            <= "10";
        elsif match_ac then
            consensus_valid       <= '1';
            consensus_sequence_id <= expected_sequence_id;
            consensus_data        <= replica_a_data;
            consensus_mask        <= "101";
            outlier_id_valid      <= '1';
            outlier_id            <= "01";
        elsif match_bc then
            consensus_valid       <= '1';
            consensus_sequence_id <= expected_sequence_id;
            consensus_data        <= replica_b_data;
            consensus_mask        <= "110";
            outlier_id_valid      <= '1';
            outlier_id            <= "00";
        end if;
    end process;
end architecture combinational;
