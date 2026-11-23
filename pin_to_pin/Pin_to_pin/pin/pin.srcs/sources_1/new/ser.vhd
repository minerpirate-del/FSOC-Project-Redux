LIBRARY ieee;
USE ieee.std_logic_1164.ALL;
USE IEEE.std_logic_unsigned.ALL;
USE IEEE.numeric_std.ALL;

library ieee;
use ieee.std_logic_1164.all;
use ieee.std_logic_unsigned.all;

entity ser is
    port (
        clk       : in  std_logic;
        valid_in  : in  std_logic;
        reset     : in  std_logic;
        data_in   : in  std_logic_vector(9 downto 0);
        valid_out : out std_logic;
        data_out  : out std_logic;
        ready     : out std_logic
    );
end entity ser;

ARCHITECTURE logic OF ser IS
	SIGNAL shift_reg : std_logic_vector(9 DOWNTO 0);
	SIGNAL enable, idle, shift : std_logic;
	
	
	SIGNAL counter : unsigned(3 DOWNTO 0);
	

	TYPE state_fsm IS (idleS, shiftS);
	SIGNAL state : state_fsm;
BEGIN
	enable <= idle AND NOT(valid_in); --if the data are valid and the system is idle, then receive the new data

	--fsm states
	PROCESS (clk)
	BEGIN
		IF rising_edge(clk) THEN
			IF reset = '0' THEN
				state <= idleS;
			ELSE
				CASE state IS
					WHEN idleS => 
						IF valid_in = '0' THEN --if the data are valid then start shifting
							state <= shiftS;
						ELSE
							state <= idleS;
						END IF;
					WHEN OTHERS => 
						IF counter = to_unsigned(9,4) THEN --if the data have been shifted 7 times, move back to receive new data
							state <= idleS;
						ELSE
							state <= shiftS;
						END IF;
				END CASE;
			END IF;
		END IF;
	END PROCESS;
	--counter

	PROCESS (clk)
		BEGIN
			IF rising_edge(clk) THEN
				IF reset = '0' OR shift = '0' THEN
					counter <= (OTHERS => '0');
				ELSE
					counter <= counter + 1;
				END IF;
			END IF;
		END PROCESS;

		--shift reg

		PROCESS (clk)
			BEGIN
				IF rising_edge(clk) THEN
					IF reset = '0' THEN
						shift_reg <= (OTHERS => '0');
					ELSIF enable = '1' THEN
						shift_reg <= data_in;
					ELSIF shift = '1' THEN
						shift_reg(8 DOWNTO 0) <= shift_reg(9 DOWNTO 1); --the right shift
						shift_reg(9) <= '0';
					END IF;
				END IF;
			END PROCESS;

			--control signals
			PROCESS (state)
				BEGIN
					IF state = idleS THEN
						valid_out <= '0'; --not valid output
						ready <= '1'; --ready to receive new data
						idle <= '1'; --the system is idle
						shift <= '0'; --no reason to shift since we don't have valid input
					ELSE
						valid_out <= '1'; --the opposite signals
						ready <= '0';
						idle <= '0';
						shift <= '1';
					END IF;
				END PROCESS;

				data_out <= shift_reg(0); --the output is the LSB of the shift register
END logic;