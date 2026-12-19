library ieee;
use ieee.std_logic_1164.all;

entity active_set_voter is
    port (
        expected_sequence_id : in std_logic_vector(15 downto 0);
        active_replica_mask  : in std_logic_vector(3 downto 0);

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

        selected_result_valid        : out std_logic;
        selected_result_sequence_id  : out std_logic_vector(15 downto 0);
        selected_result_data         : out std_logic_vector(15 downto 0);
        agreement_mask               : out std_logic_vector(3 downto 0);
        outlier_id_valid             : out std_logic;
        outlier_id                   : out std_logic_vector(1 downto 0)
    );
end entity active_set_voter;

architecture combinational of active_set_voter is
begin
    process (
        expected_sequence_id, active_replica_mask,
        replica_a_valid, replica_a_sequence_id, replica_a_data,
        replica_b_valid, replica_b_sequence_id, replica_b_data,
        replica_c_valid, replica_c_sequence_id, replica_c_data,
        replica_d_valid, replica_d_sequence_id, replica_d_data
    )
        variable eligible_a : boolean;
        variable eligible_b : boolean;
        variable eligible_c : boolean;
        variable eligible_d : boolean;
        variable match_ab   : boolean;
        variable match_ac   : boolean;
        variable match_bc   : boolean;
        variable match_bd   : boolean;
        variable match_cd   : boolean;
    begin
        eligible_a := replica_a_valid = '1' and
                      replica_a_sequence_id = expected_sequence_id;
        eligible_b := replica_b_valid = '1' and
                      replica_b_sequence_id = expected_sequence_id;
        eligible_c := replica_c_valid = '1' and
                      replica_c_sequence_id = expected_sequence_id;
        eligible_d := replica_d_valid = '1' and
                      replica_d_sequence_id = expected_sequence_id;

        match_ab := eligible_a and eligible_b and
                    replica_a_data = replica_b_data;
        match_ac := eligible_a and eligible_c and
                    replica_a_data = replica_c_data;
        match_bc := eligible_b and eligible_c and
                    replica_b_data = replica_c_data;
        match_bd := eligible_b and eligible_d and
                    replica_b_data = replica_d_data;
        match_cd := eligible_c and eligible_d and
                    replica_c_data = replica_d_data;

        selected_result_valid       <= '0';
        selected_result_sequence_id <= (others => '0');
        selected_result_data        <= (others => '0');
        agreement_mask              <= (others => '0');
        outlier_id_valid            <= '0';
        outlier_id                  <= "00";

        case active_replica_mask is
            when "0111" =>
                if eligible_a and eligible_b and eligible_c and
                   replica_a_data = replica_b_data and
                   replica_a_data = replica_c_data then
                    selected_result_valid       <= '1';
                    selected_result_sequence_id <= expected_sequence_id;
                    selected_result_data        <= replica_a_data;
                    agreement_mask              <= "0111";
                elsif match_ab then
                    selected_result_valid       <= '1';
                    selected_result_sequence_id <= expected_sequence_id;
                    selected_result_data        <= replica_a_data;
                    agreement_mask              <= "0011";
                    outlier_id_valid            <= '1';
                    outlier_id                  <= "10";
                elsif match_ac then
                    selected_result_valid       <= '1';
                    selected_result_sequence_id <= expected_sequence_id;
                    selected_result_data        <= replica_a_data;
                    agreement_mask              <= "0101";
                    outlier_id_valid            <= '1';
                    outlier_id                  <= "01";
                elsif match_bc then
                    selected_result_valid       <= '1';
                    selected_result_sequence_id <= expected_sequence_id;
                    selected_result_data        <= replica_b_data;
                    agreement_mask              <= "0110";
                    outlier_id_valid            <= '1';
                    outlier_id                  <= "00";
                end if;

            when "0110" =>
                if match_bc then
                    selected_result_valid       <= '1';
                    selected_result_sequence_id <= expected_sequence_id;
                    selected_result_data        <= replica_b_data;
                    agreement_mask              <= "0110";
                end if;

            when "0101" =>
                if match_ac then
                    selected_result_valid       <= '1';
                    selected_result_sequence_id <= expected_sequence_id;
                    selected_result_data        <= replica_a_data;
                    agreement_mask              <= "0101";
                end if;

            when "0011" =>
                if match_ab then
                    selected_result_valid       <= '1';
                    selected_result_sequence_id <= expected_sequence_id;
                    selected_result_data        <= replica_a_data;
                    agreement_mask              <= "0011";
                end if;

            when "1110" =>
                if eligible_b and eligible_c and eligible_d and
                   replica_b_data = replica_c_data and
                   replica_b_data = replica_d_data then
                    selected_result_valid       <= '1';
                    selected_result_sequence_id <= expected_sequence_id;
                    selected_result_data        <= replica_b_data;
                    agreement_mask              <= "1110";
                elsif match_bc then
                    selected_result_valid       <= '1';
                    selected_result_sequence_id <= expected_sequence_id;
                    selected_result_data        <= replica_b_data;
                    agreement_mask              <= "0110";
                    outlier_id_valid            <= '1';
                    outlier_id                  <= "11";
                elsif match_bd then
                    selected_result_valid       <= '1';
                    selected_result_sequence_id <= expected_sequence_id;
                    selected_result_data        <= replica_b_data;
                    agreement_mask              <= "1010";
                    outlier_id_valid            <= '1';
                    outlier_id                  <= "10";
                elsif match_cd then
                    selected_result_valid       <= '1';
                    selected_result_sequence_id <= expected_sequence_id;
                    selected_result_data        <= replica_c_data;
                    agreement_mask              <= "1100";
                    outlier_id_valid            <= '1';
                    outlier_id                  <= "01";
                end if;

            when others =>
                null;
        end case;
    end process;
end architecture combinational;