-- Educational RSA: compact word-serial modular multiplication.
-- All operands are unsigned; modulus > 1 and message_i < modulus_i.
library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity rsa_modmul is
    generic (WIDTH : positive := 1024; WORD_BITS : positive := 64);
    port (clk, rst, start : in std_logic;
          a, b, modulus_i : in unsigned(WIDTH-1 downto 0);
          product : out unsigned(WIDTH-1 downto 0);
          busy, done : out std_logic);
end entity;

architecture rtl of rsa_modmul is
    constant WORDS : positive := (WIDTH + 1 + WORD_BITS - 1) / WORD_BITS;
    constant PAD : positive := WORDS * WORD_BITS;
    subtype wide_t is unsigned(PAD-1 downto 0);
    type state_t is (idle, double_init, add_init, add_words,
                     reduce_init, reduce_words, choose_result, next_bit);
    signal state : state_t := idle;
    signal a_reg, n_reg, acc, work_reg, operand, saved : wide_t := (others => '0');
    signal b_reg : unsigned(WIDTH-1 downto 0) := (others => '0');
    signal bit_count : natural range 0 to WIDTH-1 := 0;
    signal word_count : natural range 0 to WORDS-1 := 0;
    signal carry : std_logic := '0';
    signal after_add : std_logic := '0';
    signal done_reg : std_logic := '0';
    signal word_rhs : unsigned(WORD_BITS-1 downto 0);
    signal word_sum : unsigned(WORD_BITS downto 0);
begin
    busy <= '0' when state = idle else '1';
    done <= done_reg;
    product <= acc(WIDTH-1 downto 0);
    -- One shared WORD_BITS-bit adder. Subtraction uses two's complement.
    word_rhs <= not operand(WORD_BITS-1 downto 0) when state = reduce_words
                else operand(WORD_BITS-1 downto 0);
    word_sum <= ('0' & work_reg(WORD_BITS-1 downto 0)) +
                ('0' & word_rhs) + 1 when carry = '1' else
                ('0' & work_reg(WORD_BITS-1 downto 0)) + ('0' & word_rhs);

    process(clk)
    begin
        if rising_edge(clk) then
            done_reg <= '0';
            if rst = '1' then
                state <= idle;
                acc <= (others => '0');
            else
                case state is
                    when idle =>
                        if start = '1' then
                            a_reg <= resize(a, PAD);
                            n_reg <= resize(modulus_i, PAD);
                            b_reg <= b;
                            acc <= (others => '0');
                            bit_count <= 0;
                            state <= double_init;
                        end if;
                    when double_init =>
                        work_reg <= shift_left(acc, 1);
                        after_add <= '0';
                        state <= reduce_init;
                    when add_init =>
                        work_reg <= acc;
                        operand <= a_reg;
                        carry <= '0';
                        word_count <= 0;
                        after_add <= '1';
                        state <= add_words;
                    when add_words | reduce_words =>
                        -- Consume least significant word, rotate new result into top.
                        work_reg <= word_sum(WORD_BITS-1 downto 0) & work_reg(PAD-1 downto WORD_BITS);
                        operand <= operand(WORD_BITS-1 downto 0) & operand(PAD-1 downto WORD_BITS);
                        carry <= word_sum(WORD_BITS);
                        if word_count = WORDS-1 then
                            if state = add_words then state <= reduce_init;
                            else state <= choose_result; end if;
                        else
                            word_count <= word_count + 1;
                        end if;
                    when reduce_init =>
                        saved <= work_reg;
                        operand <= n_reg;
                        carry <= '1';
                        word_count <= 0;
                        state <= reduce_words;
                    when choose_result =>
                        -- Final subtraction carry = 1 means no borrow.
                        if carry = '1' then acc <= work_reg;
                        else acc <= saved; end if;
                        if after_add = '0' and b_reg(WIDTH-1) = '1' then
                            state <= add_init;
                        else
                            state <= next_bit;
                        end if;
                    when next_bit =>
                        if bit_count = WIDTH-1 then
                            done_reg <= '1';
                            state <= idle;
                        else
                            bit_count <= bit_count + 1;
                            b_reg <= shift_left(b_reg, 1);
                            state <= double_init;
                        end if;
                end case;
            end if;
        end if;
    end process;
end architecture;

library ieee;
use ieee.std_logic_1164.all;
use ieee.numeric_std.all;

entity rsa_core is
    generic (WIDTH : positive := 1024; WORD_BITS : positive := 64);
    port (clk, rst, start : in std_logic;
          message_i, exponent, modulus_i : in unsigned(WIDTH-1 downto 0);
          result_o : out unsigned(WIDTH-1 downto 0);
          busy, done : out std_logic);
end entity;

architecture rtl of rsa_core is
    type state_t is (idle, scan, square_start, square_wait,
                     multiply_start, multiply_wait, advance_bit, finish);
    signal state : state_t := idle;
    signal base_reg, exp_reg, mod_reg, result_reg : unsigned(WIDTH-1 downto 0) := (others => '0');
    signal bits_left : natural range 1 to WIDTH := WIDTH;
    signal mul_start, mul_done : std_logic;
    signal mul_b, mul_product : unsigned(WIDTH-1 downto 0);
    signal done_reg : std_logic := '0';
begin
    result_o <= result_reg;
    busy <= '0' when state = idle else '1';
    done <= done_reg;
    mul_start <= '1' when state = square_start or state = multiply_start else '0';
    mul_b <= result_reg when state = square_start else base_reg;

    inst_mul : entity work.rsa_modmul(rtl)
        generic map (WIDTH => WIDTH, WORD_BITS => WORD_BITS)
        port map (clk => clk, rst => rst, start => mul_start,
                  a => result_reg, b => mul_b, modulus_i => mod_reg,
                  product => mul_product, busy => open, done => mul_done);

    process(clk)
    begin
        if rising_edge(clk) then
            done_reg <= '0';
            if rst = '1' then
                state <= idle;
                result_reg <= (others => '0');
            else
                case state is
                    when idle =>
                        if start = '1' then
                            base_reg <= message_i;
                            exp_reg <= exponent;
                            mod_reg <= modulus_i;
                            result_reg <= to_unsigned(1, WIDTH);
                            bits_left <= WIDTH;
                            state <= scan;
                        end if;
                    when scan =>
                        if exp_reg(WIDTH-1) = '1' then
                            state <= square_start;
                        elsif bits_left = 1 then
                            state <= finish;
                        else
                            exp_reg <= shift_left(exp_reg, 1);
                            bits_left <= bits_left - 1;
                        end if;
                    when square_start => state <= square_wait;
                    when square_wait =>
                        if mul_done = '1' then
                            result_reg <= mul_product;
                            if exp_reg(WIDTH-1) = '1' then state <= multiply_start;
                            else state <= advance_bit; end if;
                        end if;
                    when multiply_start => state <= multiply_wait;
                    when multiply_wait =>
                        if mul_done = '1' then
                            result_reg <= mul_product;
                            state <= advance_bit;
                        end if;
                    when advance_bit =>
                        if bits_left = 1 then state <= finish;
                        else
                            exp_reg <= shift_left(exp_reg, 1);
                            bits_left <= bits_left - 1;
                            state <= square_start;
                        end if;
                    when finish =>
                        done_reg <= '1';
                        state <= idle;
                end case;
            end if;
        end if;
    end process;
end architecture;
