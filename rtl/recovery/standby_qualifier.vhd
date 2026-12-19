library ieee;
use ieee.std_logic_1164.all;

entity standby_qualifier is
    generic (
        STANDBY_QUALIFY_SAMPLES : positive := 3
    );
    port (
        clk                  : in  std_logic;
        rst_n                : in  std_logic;
        transaction_close    : in  std_logic;
        qualification_enable : in  std_logic;
        expected_sequence_id : in  std_logic_vector(15 downto 0);
        active_replica_mask   : in  std_logic_vector(3 downto 0);
        isolated_replica_mask : in  std_logic_vector(3 downto 0);

        replica_a_valid       : in  std_logic;
        replica_a_sequence_id : in  std_logic_vector(15 downto 0);
        replica_a_data        : in  std_logic_vector(15 downto 0);
        replica_b_valid       : in  std_logic;
        replica_b_sequence_id : in  std_logic_vector(15 downto 0);
        replica_b_data        : in  std_logic_vector(15 downto 0);
        replica_c_valid       : in  std_logic;
        replica_c_sequence_id : in  std_logic_vector(15 downto 0);
        replica_c_data        : in  std_logic_vector(15 downto 0);
        replica_d_valid       : in  std_logic;
        replica_d_sequence_id : in  std_logic_vector(15 downto 0);
        replica_d_data        : in  std_logic_vector(15 downto 0);

        qualification_count : out natural range 0 to STANDBY_QUALIFY_SAMPLES;
        promotion_request   : out std_logic
    );
end entity standby_qualifier;

architecture rtl of standby_qualifier is
    signal qualification_count_reg : natural range 0 to STANDBY_QUALIFY_SAMPLES;
    signal transaction_qualifies   : std_logic;

    function current_record_is_valid(
        valid_value : std_logic;
        sequence_id : std_logic_vector(15 downto 0);
        expected_id : std_logic_vector(15 downto 0)
    ) return boolean is
    begin
        return valid_value = '1' and sequence_id = expected_id;
    end function current_record_is_valid;
begin
    qualification_count <= qualification_count_reg;

    qualification_check : process (
        expected_sequence_id,
        active_replica_mask,
        isolated_replica_mask,
        replica_a_valid, replica_a_sequence_id, replica_a_data,
        replica_b_valid, replica_b_sequence_id, replica_b_data,
        replica_c_valid, replica_c_sequence_id, replica_c_data,
        replica_d_valid, replica_d_sequence_id, replica_d_data
    )
    begin
        transaction_qualifies <= '0';

        if active_replica_mask = "0110" and
           isolated_replica_mask = "0001" then
            if current_record_is_valid(
                   replica_b_valid, replica_b_sequence_id, expected_sequence_id
               ) and
               current_record_is_valid(
                   replica_c_valid, replica_c_sequence_id, expected_sequence_id
               ) and
               current_record_is_valid(
                   replica_d_valid, replica_d_sequence_id, expected_sequence_id
               ) and
               replica_b_data = replica_c_data and
               replica_b_data = replica_d_data then
                transaction_qualifies <= '1';
            end if;
        elsif active_replica_mask = "0101" and
              isolated_replica_mask = "0010" then
            if current_record_is_valid(
                   replica_a_valid, replica_a_sequence_id, expected_sequence_id
               ) and
               current_record_is_valid(
                   replica_c_valid, replica_c_sequence_id, expected_sequence_id
               ) and
               current_record_is_valid(
                   replica_d_valid, replica_d_sequence_id, expected_sequence_id
               ) and
               replica_a_data = replica_c_data and
               replica_a_data = replica_d_data then
                transaction_qualifies <= '1';
            end if;
        elsif active_replica_mask = "0011" and
              isolated_replica_mask = "0100" then
            if current_record_is_valid(
                   replica_a_valid, replica_a_sequence_id, expected_sequence_id
               ) and
               current_record_is_valid(
                   replica_b_valid, replica_b_sequence_id, expected_sequence_id
               ) and
               current_record_is_valid(
                   replica_d_valid, replica_d_sequence_id, expected_sequence_id
               ) and
               replica_a_data = replica_b_data and
               replica_a_data = replica_d_data then
                transaction_qualifies <= '1';
            end if;
        end if;
    end process qualification_check;

    counter_update : process (clk)
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                qualification_count_reg <= 0;
            elsif qualification_enable = '0' then
                qualification_count_reg <= 0;
            elsif transaction_close = '1' then
                if transaction_qualifies = '1' then
                    if qualification_count_reg < STANDBY_QUALIFY_SAMPLES then
                        qualification_count_reg <= qualification_count_reg + 1;
                    end if;
                else
                    qualification_count_reg <= 0;
                end if;
            end if;
        end if;
    end process counter_update;

    promotion_lookahead : process (
        rst_n,
        qualification_enable,
        transaction_close,
        qualification_count_reg,
        transaction_qualifies
    )
    begin
        promotion_request <= '0';
        if rst_n = '1' and
           qualification_enable = '1' and
           transaction_close = '1' and
           qualification_count_reg = STANDBY_QUALIFY_SAMPLES - 1 and
           transaction_qualifies = '1' then
            promotion_request <= '1';
        end if;
    end process promotion_lookahead;
end architecture rtl;
