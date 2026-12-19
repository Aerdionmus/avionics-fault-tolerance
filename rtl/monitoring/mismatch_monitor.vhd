library ieee;
use ieee.std_logic_1164.all;

entity mismatch_monitor is
    generic (
        MISMATCH_PERSISTENCE : positive := 2
    );
    port (
        clk                       : in  std_logic;
        rst_n                     : in  std_logic;
        triplex_transaction_close : in  std_logic;
        outlier_id_valid          : in  std_logic;
        outlier_id                : in  std_logic_vector(1 downto 0);

        a_mismatch_count : out natural range 0 to MISMATCH_PERSISTENCE;
        b_mismatch_count : out natural range 0 to MISMATCH_PERSISTENCE;
        c_mismatch_count : out natural range 0 to MISMATCH_PERSISTENCE;

        isolation_request    : out std_logic;
        isolation_replica_id : out std_logic_vector(1 downto 0)
    );
end entity mismatch_monitor;

architecture rtl of mismatch_monitor is
    signal a_count_reg : natural range 0 to MISMATCH_PERSISTENCE;
    signal b_count_reg : natural range 0 to MISMATCH_PERSISTENCE;
    signal c_count_reg : natural range 0 to MISMATCH_PERSISTENCE;
begin
    a_mismatch_count <= a_count_reg;
    b_mismatch_count <= b_count_reg;
    c_mismatch_count <= c_count_reg;

    counter_update : process (clk)
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                a_count_reg <= 0;
                b_count_reg <= 0;
                c_count_reg <= 0;
            elsif triplex_transaction_close = '1' then
                if outlier_id_valid = '1' then
                    case outlier_id is
                        when "00" =>
                            if a_count_reg < MISMATCH_PERSISTENCE then
                                a_count_reg <= a_count_reg + 1;
                            end if;
                            b_count_reg <= 0;
                            c_count_reg <= 0;
                        when "01" =>
                            a_count_reg <= 0;
                            if b_count_reg < MISMATCH_PERSISTENCE then
                                b_count_reg <= b_count_reg + 1;
                            end if;
                            c_count_reg <= 0;
                        when "10" =>
                            a_count_reg <= 0;
                            b_count_reg <= 0;
                            if c_count_reg < MISMATCH_PERSISTENCE then
                                c_count_reg <= c_count_reg + 1;
                            end if;
                        when others =>
                            a_count_reg <= 0;
                            b_count_reg <= 0;
                            c_count_reg <= 0;
                    end case;
                else
                    a_count_reg <= 0;
                    b_count_reg <= 0;
                    c_count_reg <= 0;
                end if;
            end if;
        end if;
    end process counter_update;

    isolation_lookahead : process (
        rst_n,
        triplex_transaction_close,
        outlier_id_valid,
        outlier_id,
        a_count_reg,
        b_count_reg,
        c_count_reg
    )
    begin
        isolation_request    <= '0';
        isolation_replica_id <= "00";

        if rst_n = '1' and
           triplex_transaction_close = '1' and
           outlier_id_valid = '1' then
            case outlier_id is
                when "00" =>
                    if a_count_reg = MISMATCH_PERSISTENCE - 1 then
                        isolation_request    <= '1';
                        isolation_replica_id <= "00";
                    end if;
                when "01" =>
                    if b_count_reg = MISMATCH_PERSISTENCE - 1 then
                        isolation_request    <= '1';
                        isolation_replica_id <= "01";
                    end if;
                when "10" =>
                    if c_count_reg = MISMATCH_PERSISTENCE - 1 then
                        isolation_request    <= '1';
                        isolation_replica_id <= "10";
                    end if;
                when others =>
                    null;
            end case;
        end if;
    end process isolation_lookahead;
end architecture rtl;
