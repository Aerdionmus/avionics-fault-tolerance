library ieee;
use ieee.std_logic_1164.all;
use work.avft_types_pkg.all;

entity management_unit is
    port (
        clk                          : in  std_logic;
        rst_n                        : in  std_logic;
        transaction_close            : in  std_logic;
        agreement_mask               : in  std_logic_vector(3 downto 0);
        outlier_id_valid             : in  std_logic;
        outlier_id                   : in  std_logic_vector(1 downto 0);
        isolation_request            : in  std_logic;
        isolation_replica_id         : in  std_logic_vector(1 downto 0);
        standby_qualification_active : in  std_logic;
        promotion_request            : in  std_logic;

        system_mode           : out std_logic_vector(3 downto 0);
        active_replica_mask   : out std_logic_vector(3 downto 0);
        suspect_replica_mask  : out std_logic_vector(3 downto 0);
        isolated_replica_mask : out std_logic_vector(3 downto 0);
        standby_ready         : out std_logic
    );
end entity management_unit;

architecture rtl of management_unit is
    signal mode_reg          : system_mode_t;
    signal active_mask_reg   : std_logic_vector(3 downto 0);
    signal suspect_mask_reg  : std_logic_vector(3 downto 0);
    signal isolated_mask_reg : std_logic_vector(3 downto 0);

    function valid_isolation_request(
        close_value : std_logic;
        request_value : std_logic;
        replica_id : std_logic_vector(1 downto 0);
        current_mode : system_mode_t;
        active_mask : std_logic_vector(3 downto 0)
    ) return boolean is
    begin
        if close_value /= '1' or request_value /= '1' then
            return false;
        end if;

        if current_mode /= MODE_TRIPLEX_NOMINAL and
           current_mode /= MODE_TRIPLEX_SUSPECT then
            return false;
        end if;

        case replica_id is
            when REPLICA_A_ID =>
                return active_mask(0) = '1';
            when REPLICA_B_ID =>
                return active_mask(1) = '1';
            when REPLICA_C_ID =>
                return active_mask(2) = '1';
            when others =>
                return false;
        end case;
    end function valid_isolation_request;

    function valid_promotion_configuration(
        active_mask : std_logic_vector(3 downto 0);
        isolated_mask : std_logic_vector(3 downto 0)
    ) return boolean is
    begin
        return (active_mask = "0110" and isolated_mask = "0001") or
               (active_mask = "0101" and isolated_mask = "0010") or
               (active_mask = "0011" and isolated_mask = "0100");
    end function valid_promotion_configuration;

    function promotion_is_eligible(
        reset_n : std_logic;
        close_value : std_logic;
        request_value : std_logic;
        qualification_active : std_logic;
        current_mode : system_mode_t;
        active_mask : std_logic_vector(3 downto 0);
        isolated_mask : std_logic_vector(3 downto 0)
    ) return boolean is
    begin
        return reset_n = '1' and
               close_value = '1' and
               request_value = '1' and
               qualification_active = '1' and
               (current_mode = MODE_DEGRADED_DUPLEX or
                current_mode = MODE_SPARE_QUALIFYING) and
               valid_promotion_configuration(active_mask, isolated_mask);
    end function promotion_is_eligible;
begin
    system_mode           <= mode_reg;
    active_replica_mask   <= active_mask_reg;
    suspect_replica_mask  <= suspect_mask_reg;
    isolated_replica_mask <= isolated_mask_reg;

    state_update : process (clk)
    begin
        if rising_edge(clk) then
            if rst_n = '0' then
                mode_reg          <= MODE_INITIALISING;
                active_mask_reg   <= INITIAL_ACTIVE_MASK;
                suspect_mask_reg  <= "0000";
                isolated_mask_reg <= "0000";
            elsif mode_reg = MODE_INITIALISING then
                mode_reg         <= MODE_TRIPLEX_NOMINAL;
                suspect_mask_reg <= "0000";
            elsif transaction_close = '1' then
                if promotion_is_eligible(
                    rst_n,
                    transaction_close,
                    promotion_request,
                    standby_qualification_active,
                    mode_reg,
                    active_mask_reg,
                    isolated_mask_reg
                ) then
                    active_mask_reg(3) <= '1';
                    suspect_mask_reg   <= "0000";
                    mode_reg            <= MODE_TRIPLEX_RECOVERED;
                elsif valid_isolation_request(
                    transaction_close,
                    isolation_request,
                    isolation_replica_id,
                    mode_reg,
                    active_mask_reg
                ) then
                    case isolation_replica_id is
                        when REPLICA_A_ID =>
                            active_mask_reg(0)   <= '0';
                            isolated_mask_reg(0) <= '1';
                        when REPLICA_B_ID =>
                            active_mask_reg(1)   <= '0';
                            isolated_mask_reg(1) <= '1';
                        when REPLICA_C_ID =>
                            active_mask_reg(2)   <= '0';
                            isolated_mask_reg(2) <= '1';
                        when others =>
                            null;
                    end case;
                    suspect_mask_reg <= "0000";
                    mode_reg         <= MODE_DEGRADED_DUPLEX;
                elsif mode_reg = MODE_DEGRADED_DUPLEX and
                      standby_qualification_active = '1' then
                    mode_reg <= MODE_SPARE_QUALIFYING;
                elsif mode_reg = MODE_TRIPLEX_NOMINAL or
                      mode_reg = MODE_TRIPLEX_SUSPECT then
                    if agreement_mask = active_mask_reg then
                        suspect_mask_reg <= "0000";
                        mode_reg         <= MODE_TRIPLEX_NOMINAL;
                    elsif agreement_mask = "0000" then
                        null;
                    elsif outlier_id_valid = '1' then
                        case outlier_id is
                            when REPLICA_A_ID =>
                                suspect_mask_reg <= "0001";
                                mode_reg         <= MODE_TRIPLEX_SUSPECT;
                            when REPLICA_B_ID =>
                                suspect_mask_reg <= "0010";
                                mode_reg         <= MODE_TRIPLEX_SUSPECT;
                            when REPLICA_C_ID =>
                                suspect_mask_reg <= "0100";
                                mode_reg         <= MODE_TRIPLEX_SUSPECT;
                            when others =>
                                null;
                        end case;
                    end if;
                elsif mode_reg = MODE_TRIPLEX_RECOVERED then
                    if agreement_mask = active_mask_reg then
                        suspect_mask_reg <= "0000";
                    end if;
                end if;
            end if;
        end if;
    end process state_update;

    standby_ready_lookahead : process (
        rst_n,
        transaction_close,
        promotion_request,
        standby_qualification_active,
        mode_reg,
        active_mask_reg,
        isolated_mask_reg
    )
    begin
        standby_ready <= '0';
        if promotion_is_eligible(
            rst_n,
            transaction_close,
            promotion_request,
            standby_qualification_active,
            mode_reg,
            active_mask_reg,
            isolated_mask_reg
        ) then
            standby_ready <= '1';
        end if;
    end process standby_ready_lookahead;
end architecture rtl;
