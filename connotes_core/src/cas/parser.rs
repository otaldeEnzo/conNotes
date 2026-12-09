use super::ast::{Expr, InequalityOp, LimitDir, MathConst};

#[derive(Debug, Clone, PartialEq)]
enum Token {
    Num(f64),
    Ident(String),
    Plus,
    Minus,
    Star,
    Slash,
    ModOp,
    Caret,
    Bang,
    Prime,
    Degree,
    Eq,
    Lt,
    Le,
    Gt,
    Ge,
    Comma,
    Semi,
    Amp,
    NewlineSep, // `\\` inside matrices/cases
    LParen,
    RParen,
    LBrace,
    RBrace,
    LBracket,
    RBracket,
    Pipe,
    LFloor,
    RFloor,
    LCeil,
    RCeil,
    Frac,
    Sqrt,
    Binom,
    Partial,
    Pi,
    Inf,
    IntOp,
    LimOp,
    SumOp,
    ProdOp,
    To,
    BeginEnv(String),
    EndEnv(String),
}

pub fn parse_expression(input: &str) -> Result<Expr, String> {
    let cleaned = preprocess_input(input);
    if cleaned.is_empty() {
        return Err("Expressao vazia".to_string());
    }
    let tokens = tokenize(&cleaned)?;
    if tokens.is_empty() {
        return Err("Expressao vazia".to_string());
    }
    let mut parser = Parser {
        tokens,
        pos: 0,
        depth: 0,
    };
    let expr = parser.parse_system()?;
    if parser.pos < parser.tokens.len() {
        return Err(format!(
            "Token inesperado proximo a {:?}",
            parser.tokens[parser.pos]
        ));
    }
    Ok(expr)
}

fn preprocess_input(raw: &str) -> String {
    let mut s = raw.trim().to_string();
    // Strip outer LaTeX display/inline delimiters iteratively
    loop {
        let trimmed = s.trim();
        if trimmed.starts_with("$$") && trimmed.ends_with("$$") && trimmed.len() >= 4 {
            s = trimmed[2..trimmed.len() - 2].to_string();
        } else if trimmed.starts_with('$') && trimmed.ends_with('$') && trimmed.len() >= 2 {
            s = trimmed[1..trimmed.len() - 1].to_string();
        } else if trimmed.starts_with(r"\[") && trimmed.ends_with(r"\]") && trimmed.len() >= 4 {
            s = trimmed[2..trimmed.len() - 2].to_string();
        } else if trimmed.starts_with(r"\(") && trimmed.ends_with(r"\)") && trimmed.len() >= 4 {
            s = trimmed[2..trimmed.len() - 2].to_string();
        } else {
            break;
        }
    }

    // Normalize common OCR styling, spacing, and Unicode math characters
    for noise in [
        r"\displaystyle",
        r"\textstyle",
        r"\scriptstyle",
        r"\limits",
        r"\nolimits",
        r"\bigl",
        r"\bigr",
        r"\Bigl",
        r"\Bigr",
        r"\big",
        r"\Big",
        r"\bigg",
        r"\Bigg",
        r"\left.",
        r"\right.",
        r"\left",
        r"\right",
        r"\!",
    ] {
        s = s.replace(noise, "");
    }
    s = s
        .replace(r"\,", " ")
        .replace(r"\;", " ")
        .replace(r"\:", " ")
        .replace(r"\quad", " ")
        .replace(r"\qquad", " ")
        .replace(r"\dfrac", r"\frac")
        .replace(r"\tfrac", r"\frac")
        .replace(r"\mathbf", "")
        .replace(r"\boldsymbol", "")
        .replace(r"\mathit", "")
        .replace(r"\mathsf", "")
        .replace(r"\mathbb", "")
        .replace(r"\mathcal", "")
        .replace(r"\textbf", "")
        .replace(r"\textit", "")
        .replace(r"\mathrm{d}", "d")
        .replace(r"\text{d}", "d")
        .replace(r"\operatorname{d}", "d")
        .replace(r"\thinspace", " ")
        .replace(r"\medspace", " ")
        .replace(r"\thickspace", " ")
        .replace(r"^{\prime\prime\prime}", "'''")
        .replace(r"^{\prime \prime \prime}", "'''")
        .replace(r"^{\prime\prime}", "''")
        .replace(r"^{\prime \prime}", "''")
        .replace(r"^{\prime}", "'")
        .replace(r"^\prime", "'")
        .replace(r"\prime", "'")
        .replace('′', "'")
        .replace(r"\cdot", "*")
        .replace(r"\times", "*")
        .replace(r"\div", "/")
        .replace('×', "*")
        .replace('÷', "/")
        .replace('·', "*")
        .replace('−', "-")
        .replace('–', "-")
        .replace('²', "^2")
        .replace('³', "^3")
        .replace('⁴', "^4")
        .replace('≤', r"\le ")
        .replace('≥', r"\ge ")
        .replace('∏', r"\prod ")
        .replace('∂', r"\partial ")
        .replace('π', r"\pi ")
        .replace('θ', r"\theta ")
        .replace('α', r"\alpha ")
        .replace('β', r"\beta ")
        .replace('γ', r"\gamma ")
        .replace('δ', r"\delta ")
        .replace('λ', r"\lambda ")
        .replace('μ', r"\mu ")
        .replace('σ', r"\sigma ")
        .replace('φ', r"\phi ")
        .replace('ω', r"\omega ")
        .replace('∞', r"\infty ")
        .replace('√', r"\sqrt")
        .replace('∫', r"\int ")
        .replace('∑', r"\sum ");

    // Collapse spaces between digits left by OCR (e.g. "1 6" -> "16", "1\,000" -> "1000")
    let chars: Vec<char> = s.chars().collect();
    let mut collapsed = String::with_capacity(s.len());
    let mut idx = 0;
    while idx < chars.len() {
        if chars[idx].is_whitespace()
            && collapsed.chars().last().is_some_and(|c| c.is_ascii_digit())
        {
            let mut j = idx;
            while j < chars.len() && chars[j].is_whitespace() {
                j += 1;
            }
            if j < chars.len() && chars[j].is_ascii_digit() {
                idx = j;
                continue;
            }
        }
        collapsed.push(chars[idx]);
        idx += 1;
    }
    s = collapsed;

    // Strip leading exercise labels like "(a)", "(b)", "a)", "b)", "1) x^2..."
    let t = s.trim();
    if t.len() > 3
        && t.starts_with('(')
        && t.as_bytes()[1].is_ascii_alphabetic()
        && t.as_bytes()[2] == b')'
    {
        s = t[3..].to_string();
    } else if t.len() > 2 && t.as_bytes()[0].is_ascii_alphabetic() && t.as_bytes()[1] == b')' {
        s = t[2..].to_string();
    } else if let Some(idx) = t.find(')') {
        if idx > 0
            && idx <= 3
            && t[..idx].bytes().all(|b| b.is_ascii_digit())
            && t.as_bytes().get(idx + 1) == Some(&b' ')
            && !t[idx + 1..].trim().is_empty()
        {
            s = t[idx + 1..].to_string();
        }
    }

    // Strip stray trailing prose punctuation left by OCR (e.g. `.`, `,`, `?`)
    let mut trimmed = s.trim().to_string();
    while trimmed.ends_with('.') || trimmed.ends_with(',') || trimmed.ends_with('?') {
        trimmed.pop();
        trimmed = trimmed.trim_end().to_string();
    }
    trimmed
}

fn tokenize(s: &str) -> Result<Vec<Token>, String> {
    let chars: Vec<char> = s.chars().collect();
    let mut tokens = Vec::new();
    let mut i = 0;

    while i < chars.len() {
        let c = chars[i];
        if c.is_whitespace() {
            i += 1;
            continue;
        }

        // Handle degree symbol
        if c == '°' {
            tokens.push(Token::Degree);
            i += 1;
            continue;
        }

        // Numbers (including decimals)
        if c.is_ascii_digit() || (c == '.' && i + 1 < chars.len() && chars[i + 1].is_ascii_digit())
        {
            let start = i;
            let mut has_dot = false;
            while i < chars.len() {
                let ch = chars[i];
                if ch.is_ascii_digit() {
                    i += 1;
                } else if ch == '.' && !has_dot {
                    has_dot = true;
                    i += 1;
                } else {
                    break;
                }
            }
            let num_str: String = chars[start..i].iter().collect();
            let val: f64 = num_str
                .parse()
                .map_err(|_| format!("Numero invalido: {num_str}"))?;
            tokens.push(Token::Num(val));
            continue;
        }

        // LaTeX commands starting with '\'
        if c == '\\' {
            if i + 1 < chars.len() && chars[i + 1] == '\\' {
                tokens.push(Token::NewlineSep);
                i += 2;
                continue;
            }
            if i + 1 < chars.len() && (chars[i + 1] == '{' || chars[i + 1] == '}') {
                i += 2;
                continue;
            }
            i += 1;
            let start = i;
            while i < chars.len() && chars[i].is_ascii_alphabetic() {
                i += 1;
            }
            let cmd: String = chars[start..i].iter().collect();
            match cmd.as_str() {
                "frac" => tokens.push(Token::Frac),
                "sqrt" => tokens.push(Token::Sqrt),
                "binom" => tokens.push(Token::Binom),
                "partial" => tokens.push(Token::Partial),
                "pi" => tokens.push(Token::Pi),
                "infty" => tokens.push(Token::Inf),
                "int" | "oint" => tokens.push(Token::IntOp),
                "lim" => tokens.push(Token::LimOp),
                "sum" => tokens.push(Token::SumOp),
                "prod" => tokens.push(Token::ProdOp),
                "to" | "rightarrow" => tokens.push(Token::To),
                "lt" => tokens.push(Token::Lt),
                "le" | "leq" | "leqslant" => tokens.push(Token::Le),
                "gt" => tokens.push(Token::Gt),
                "ge" | "geq" | "geqslant" => tokens.push(Token::Ge),
                "mod" | "bmod" => tokens.push(Token::ModOp),
                "lfloor" => tokens.push(Token::LFloor),
                "rfloor" => tokens.push(Token::RFloor),
                "lceil" => tokens.push(Token::LCeil),
                "rceil" => tokens.push(Token::RCeil),
                "vert" | "lvert" | "rvert" | "mid" => tokens.push(Token::Pipe),
                "circ" => {
                    // If preceded by '^', replace trailing Caret with Degree token
                    if matches!(tokens.last(), Some(Token::Caret)) {
                        tokens.pop();
                    }
                    tokens.push(Token::Degree);
                }
                "text" | "mathrm" | "operatorname" => {
                    // Consume braced identifier if present
                    while i < chars.len() && chars[i].is_whitespace() {
                        i += 1;
                    }
                    if i < chars.len() && chars[i] == '{' {
                        i += 1;
                        let inner_start = i;
                        while i < chars.len() && chars[i] != '}' {
                            i += 1;
                        }
                        let inner: String = chars[inner_start..i].iter().collect();
                        if i < chars.len() && chars[i] == '}' {
                            i += 1;
                        }
                        let clean = inner.trim().to_string();
                        if !clean.is_empty() {
                            tokens.push(Token::Ident(clean));
                        }
                    }
                }
                "begin" | "end" => {
                    while i < chars.len() && chars[i].is_whitespace() {
                        i += 1;
                    }
                    if i < chars.len() && chars[i] == '{' {
                        i += 1;
                        let env_start = i;
                        while i < chars.len() && chars[i] != '}' {
                            i += 1;
                        }
                        let env: String = chars[env_start..i].iter().collect();
                        if i < chars.len() && chars[i] == '}' {
                            i += 1;
                        }
                        if cmd == "begin" {
                            tokens.push(Token::BeginEnv(env));
                        } else {
                            tokens.push(Token::EndEnv(env));
                        }
                    }
                }
                "arcsin" => tokens.push(Token::Ident("asin".to_string())),
                "arccos" => tokens.push(Token::Ident("acos".to_string())),
                "arctan" => tokens.push(Token::Ident("atan".to_string())),
                "arsinh" => tokens.push(Token::Ident("asinh".to_string())),
                "arcosh" => tokens.push(Token::Ident("acosh".to_string())),
                "artanh" => tokens.push(Token::Ident("atanh".to_string())),
                "sin" | "cos" | "tan" | "csc" | "sec" | "cot" | "sinh" | "cosh" | "tanh"
                | "asinh" | "acosh" | "atanh" | "ln" | "log" | "log2" | "exp" | "abs" | "gcd"
                | "lcm" => tokens.push(Token::Ident(cmd)),
                "theta" | "alpha" | "beta" | "gamma" | "delta" | "epsilon" | "lambda" | "mu"
                | "sigma" | "tau" | "rho" | "phi" | "psi" | "omega" => {
                    tokens.push(Token::Ident(cmd))
                }
                "" => {}
                other => tokens.push(Token::Ident(other.to_string())),
            }
            continue;
        }

        // Identifiers / variables / function names (stop before LaTeX subscript `_{` or `_\`)
        if c.is_ascii_alphabetic() {
            let start = i;
            while i < chars.len()
                && (chars[i].is_ascii_alphanumeric()
                    || (chars[i] == '_'
                        && i + 1 < chars.len()
                        && chars[i + 1].is_ascii_alphanumeric()))
            {
                i += 1;
            }
            let ident: String = chars[start..i].iter().collect();
            match ident.as_str() {
                "pi" | "PI" => tokens.push(Token::Pi),
                "inf" | "infinity" => tokens.push(Token::Inf),
                _ => {
                    if let Some((func_part, var_part)) = split_fused_func_ident(&ident) {
                        tokens.push(Token::Ident(func_part.to_string()));
                        tokens.push(Token::Ident(var_part.to_string()));
                    } else {
                        tokens.push(Token::Ident(ident));
                    }
                }
            }
            continue;
        }

        // Two-char arrow `->`, inequalities `<=`, `>=`
        if c == '-' && i + 1 < chars.len() && chars[i + 1] == '>' {
            tokens.push(Token::To);
            i += 2;
            continue;
        }
        if c == '<' && i + 1 < chars.len() && chars[i + 1] == '=' {
            tokens.push(Token::Le);
            i += 2;
            continue;
        }
        if c == '>' && i + 1 < chars.len() && chars[i + 1] == '=' {
            tokens.push(Token::Ge);
            i += 2;
            continue;
        }

        match c {
            '+' => tokens.push(Token::Plus),
            '-' => tokens.push(Token::Minus),
            '*' => tokens.push(Token::Star),
            '/' => tokens.push(Token::Slash),
            '%' => tokens.push(Token::ModOp),
            '^' => {
                // Handle `^{\circ}` directly
                let remaining: String = chars[i..].iter().collect();
                if remaining.starts_with(r"^{\circ}") {
                    tokens.push(Token::Degree);
                    i += r"^{\circ}".len();
                    continue;
                }
                tokens.push(Token::Caret);
            }
            '!' => tokens.push(Token::Bang),
            '\'' => tokens.push(Token::Prime),
            '=' => tokens.push(Token::Eq),
            '<' => tokens.push(Token::Lt),
            '>' => tokens.push(Token::Gt),
            ',' => tokens.push(Token::Comma),
            ';' => tokens.push(Token::Semi),
            '&' => tokens.push(Token::Amp),
            '(' => tokens.push(Token::LParen),
            ')' => tokens.push(Token::RParen),
            '{' => tokens.push(Token::LBrace),
            '}' => tokens.push(Token::RBrace),
            '[' => tokens.push(Token::LBracket),
            ']' => tokens.push(Token::RBracket),
            '|' => tokens.push(Token::Pipe),
            '_' => {
                tokens.push(Token::Ident("_".to_string()));
            }
            '.' => {
                // Ignore stray standalone dots that are not part of decimals
            }
            other => return Err(format!("Caractere nao suportado: '{other}'")),
        }
        i += 1;
    }

    Ok(tokens)
}

const MAX_PARSE_DEPTH: usize = 64;

struct Parser {
    tokens: Vec<Token>,
    pos: usize,
    depth: usize,
}

impl Parser {
    fn enter_depth(&mut self) -> Result<(), String> {
        if self.depth >= MAX_PARSE_DEPTH {
            return Err("Profundidade maxima de expressao excedida".to_string());
        }
        self.depth += 1;
        Ok(())
    }

    fn leave_depth(&mut self) {
        self.depth = self.depth.saturating_sub(1);
    }
    fn peek(&self) -> Option<&Token> {
        self.tokens.get(self.pos)
    }

    fn peek_at(&self, offset: usize) -> Option<&Token> {
        self.tokens.get(self.pos + offset)
    }

    fn next(&mut self) -> Option<Token> {
        if self.pos < self.tokens.len() {
            let t = self.tokens[self.pos].clone();
            self.pos += 1;
            Ok_opt(t)
        } else {
            None
        }
    }

    fn expect(&mut self, expected: &Token) -> Result<(), String> {
        match self.peek() {
            Some(t) if t == expected => {
                self.pos += 1;
                Ok(())
            }
            other => Err(format!("Esperado {:?}, encontrado {:?}", expected, other)),
        }
    }

    fn parse_system(&mut self) -> Result<Expr, String> {
        if let Some(Token::BeginEnv(env)) = self.peek().cloned() {
            if matches!(
                env.as_str(),
                "cases" | "aligned" | "align" | "align*" | "gather" | "gather*"
            ) {
                self.pos += 1;
                let mut eqs = Vec::new();
                while let Some(tok) = self.peek() {
                    if matches!(tok, Token::EndEnv(e) if e == &env) {
                        self.pos += 1;
                        break;
                    }
                    if matches!(tok, Token::NewlineSep | Token::Semi | Token::Amp) {
                        self.pos += 1;
                        continue;
                    }
                    eqs.push(self.parse_equation()?);
                    while matches!(
                        self.peek(),
                        Some(Token::NewlineSep | Token::Semi | Token::Amp)
                    ) {
                        self.pos += 1;
                    }
                }
                return Ok(if eqs.len() == 1 {
                    eqs.into_iter().next().unwrap()
                } else {
                    Expr::System(eqs)
                });
            }
        }

        let first = self.parse_equation()?;
        let can_split_comma = matches!(first, Expr::Equation(_, _) | Expr::Inequality { .. });
        if !matches!(self.peek(), Some(Token::Semi)) &&
            !(can_split_comma && matches!(self.peek(), Some(Token::Comma))) {
            return Ok(first);
        }
        let mut eqs = vec![first];
        while matches!(self.peek(), Some(Token::Semi)) ||
            (can_split_comma && matches!(self.peek(), Some(Token::Comma))) {
            self.pos += 1;
            if self.peek().is_none() {
                break;
            }
            eqs.push(self.parse_equation()?);
        }
        Ok(if eqs.len() == 1 {
            eqs.into_iter().next().unwrap()
        } else {
            Expr::System(eqs)
        })
    }

    fn parse_equation(&mut self) -> Result<Expr, String> {
        let lhs = self.parse_add_sub()?;
        let first_op = match self.peek() {
            Some(Token::Eq) => {
                self.pos += 1;
                let rhs = self.parse_add_sub()?;
                return Ok(Expr::Equation(Box::new(lhs), Box::new(rhs)));
            }
            Some(Token::Lt) => Some(InequalityOp::Lt),
            Some(Token::Le) => Some(InequalityOp::Le),
            Some(Token::Gt) => Some(InequalityOp::Gt),
            Some(Token::Ge) => Some(InequalityOp::Ge),
            _ => None,
        };
        let Some(op1) = first_op else {
            return Ok(lhs);
        };
        self.pos += 1;
        let mut prev_rhs = self.parse_add_sub()?;
        let mut chain = vec![Expr::Inequality(
            Box::new(lhs),
            op1,
            Box::new(prev_rhs.clone()),
        )];
        while let Some(next_op) = match self.peek() {
            Some(Token::Lt) => Some(InequalityOp::Lt),
            Some(Token::Le) => Some(InequalityOp::Le),
            Some(Token::Gt) => Some(InequalityOp::Gt),
            Some(Token::Ge) => Some(InequalityOp::Ge),
            _ => None,
        } {
            self.pos += 1;
            let next_rhs = self.parse_add_sub()?;
            chain.push(Expr::Inequality(
                Box::new(prev_rhs),
                next_op,
                Box::new(next_rhs.clone()),
            ));
            prev_rhs = next_rhs;
        }
        if chain.len() == 1 {
            Ok(chain.into_iter().next().unwrap())
        } else {
            Ok(Expr::System(chain))
        }
    }

    fn parse_add_sub(&mut self) -> Result<Expr, String> {
        let mut left = self.parse_mul_div()?;
        loop {
            match self.peek() {
                Some(Token::Plus) => {
                    self.pos += 1;
                    let right = self.parse_mul_div()?;
                    left = Expr::add(left, right);
                }
                Some(Token::Minus) => {
                    self.pos += 1;
                    let right = self.parse_mul_div()?;
                    left = Expr::sub(left, right);
                }
                _ => break,
            }
        }
        Ok(left)
    }

    fn can_start_implicit_mul(&self) -> bool {
        matches!(
            self.peek(),
            Some(
                Token::Ident(_)
                    | Token::LParen
                    | Token::LBracket
                    | Token::Frac
                    | Token::Sqrt
                    | Token::Binom
                    | Token::LFloor
                    | Token::LCeil
                    | Token::Pi
                    | Token::Inf
                    | Token::IntOp
                    | Token::LimOp
                    | Token::SumOp
                    | Token::ProdOp
                    | Token::BeginEnv(_)
            )
        ) && !matches!(self.peek(), Some(Token::Ident(s)) if s == "_" || is_differential_dx(s, self.peek_at(1)))
    }

    fn parse_mul_div(&mut self) -> Result<Expr, String> {
        let mut left = self.parse_unary()?;
        loop {
            match self.peek() {
                Some(Token::Star) => {
                    self.pos += 1;
                    let right = self.parse_unary()?;
                    left = Expr::mul(left, right);
                }
                Some(Token::Slash) => {
                    self.pos += 1;
                    let right = self.parse_unary()?;
                    left = Expr::div(left, right);
                }
                Some(Token::ModOp) => {
                    self.pos += 1;
                    let right = self.parse_unary()?;
                    left = Expr::Func("mod".to_string(), vec![left, right]);
                }
                _ if self.can_start_implicit_mul() => {
                    let right = self.parse_unary()?;
                    left = Expr::mul(left, right);
                }
                _ => break,
            }
        }
        Ok(left)
    }

    fn parse_unary(&mut self) -> Result<Expr, String> {
        match self.peek() {
            Some(Token::Minus) => {
                self.pos += 1;
                Ok(Expr::neg(self.parse_unary()?))
            }
            Some(Token::Plus) => {
                self.pos += 1;
                self.parse_unary()
            }
            _ => self.parse_power(),
        }
    }

    fn parse_power(&mut self) -> Result<Expr, String> {
        let mut base = self.parse_postfix()?;
        if matches!(self.peek(), Some(Token::Caret)) {
            // Do not consume trailing limit direction suffixes `^+`, `^-`, `^{+}`, `^{-}` before `}`.
            let is_limit_dir_suffix = (matches!(self.peek_at(1), Some(Token::Plus | Token::Minus))
                && matches!(self.peek_at(2), Some(Token::RBrace)))
                || (matches!(self.peek_at(1), Some(Token::LBrace))
                    && matches!(self.peek_at(2), Some(Token::Plus | Token::Minus))
                    && matches!(self.peek_at(3), Some(Token::RBrace)));
            if !is_limit_dir_suffix {
                self.pos += 1;
                let exp = self.parse_unary()?;
                base = Expr::pow(base, exp);
            }
        }
        Ok(base)
    }

    fn parse_postfix(&mut self) -> Result<Expr, String> {
        let mut expr = self.parse_primary()?;
        loop {
            match self.peek() {
                Some(Token::Bang) => {
                    self.pos += 1;
                    expr = Expr::Func("factorial".to_string(), vec![expr]);
                }
                Some(Token::Prime) => {
                    let mut order = 0u32;
                    while matches!(self.peek(), Some(Token::Prime)) {
                        self.pos += 1;
                        order += 1;
                    }
                    let var = pick_prime_var(&expr);
                    expr = Expr::Derivative {
                        expr: Box::new(expr),
                        var,
                        order,
                    };
                }
                Some(Token::Degree) => {
                    self.pos += 1;
                    expr = Expr::Deg(Box::new(expr));
                }
                _ => break,
            }
        }
        Ok(expr)
    }

    fn parse_primary(&mut self) -> Result<Expr, String> {
        self.enter_depth()?;
        let res = self.parse_primary_inner();
        self.leave_depth();
        res
    }

    fn parse_primary_inner(&mut self) -> Result<Expr, String> {
        let tok = self
            .peek()
            .cloned()
            .ok_or_else(|| "Fim inesperado da expressao".to_string())?;
        match tok {
            Token::Num(n) => {
                self.pos += 1;
                Ok(Expr::Num(n))
            }
            Token::Pi => {
                self.pos += 1;
                Ok(Expr::Const(MathConst::Pi))
            }
            Token::Inf => {
                self.pos += 1;
                Ok(Expr::Const(MathConst::Inf))
            }
            Token::LParen => {
                self.pos += 1;
                let e = self.parse_add_sub()?;
                self.expect(&Token::RParen)?;
                Ok(e)
            }
            Token::LBrace => {
                self.pos += 1;
                let e = self.parse_add_sub()?;
                self.expect(&Token::RBrace)?;
                Ok(e)
            }
            Token::Pipe => {
                self.pos += 1;
                let e = self.parse_add_sub()?;
                self.expect(&Token::Pipe)?;
                if matches!(e, Expr::Matrix(_)) {
                    Ok(Expr::Func("det".to_string(), vec![e]))
                } else {
                    Ok(Expr::Func("abs".to_string(), vec![e]))
                }
            }
            Token::LFloor => {
                self.pos += 1;
                let e = self.parse_add_sub()?;
                self.expect(&Token::RFloor)?;
                Ok(Expr::Func("floor".to_string(), vec![e]))
            }
            Token::LCeil => {
                self.pos += 1;
                let e = self.parse_add_sub()?;
                self.expect(&Token::RCeil)?;
                Ok(Expr::Func("ceil".to_string(), vec![e]))
            }
            Token::LBracket => self.parse_bracket_matrix_or_vector(),
            Token::BeginEnv(env) => self.parse_latex_matrix(&env),
            Token::Frac => self.parse_frac_or_derivative(),
            Token::Sqrt => self.parse_sqrt(),
            Token::Binom => self.parse_binom(),
            Token::IntOp => self.parse_integral(),
            Token::LimOp => self.parse_limit(),
            Token::SumOp => self.parse_sum(),
            Token::ProdOp => self.parse_product(),
            Token::Ident(name) => self.parse_ident_or_func(name),
            other => Err(format!("Token inesperado: {other:?}")),
        }
    }

    fn parse_braced_arg(&mut self) -> Result<Expr, String> {
        if matches!(self.peek(), Some(Token::LBrace)) {
            self.pos += 1;
            let e = self.parse_add_sub()?;
            self.expect(&Token::RBrace)?;
            Ok(e)
        } else {
            self.parse_postfix()
        }
    }

    fn parse_frac_or_derivative(&mut self) -> Result<Expr, String> {
        self.pos += 1; // consume Frac
        // Check for `\frac{d}{dx}` or `\frac{d^2}{dx^2}`
        let saved = self.pos;
        if let Ok((var, order, inline_target)) = self.try_parse_diff_operator() {
            let target = if let Some(t) = inline_target {
                t
            } else if matches!(self.peek(), Some(Token::LParen)) {
                self.pos += 1;
                let inner = self.parse_add_sub()?;
                self.expect(&Token::RParen)?;
                inner
            } else if matches!(self.peek(), Some(Token::LBracket)) {
                self.pos += 1;
                let inner = self.parse_add_sub()?;
                self.expect(&Token::RBracket)?;
                inner
            } else {
                self.parse_mul_div()?
            };
            return Ok(Expr::Derivative {
                expr: Box::new(target),
                var,
                order,
            });
        }
        self.pos = saved;
        let num = self.parse_braced_arg()?;
        let den = self.parse_braced_arg()?;
        Ok(Expr::div(num, den))
    }

    fn try_parse_diff_operator(&mut self) -> Result<(String, u32, Option<Expr>), String> {
        self.expect(&Token::LBrace)?;
        let (order, inline_target) = match self.next() {
            Some(Token::Ident(ref s)) if s == "d" => {
                let ord = self.consume_diff_order()?;
                let target = if !matches!(self.peek(), Some(Token::RBrace)) {
                    Some(self.parse_add_sub()?)
                } else {
                    None
                };
                (ord, target)
            }
            Some(Token::Ident(ref s)) if s.starts_with('d') && s.len() >= 2 => {
                (1, Some(Expr::Var(s[1..].to_string())))
            }
            Some(Token::Partial) => {
                let ord = self.consume_diff_order()?;
                let target = if !matches!(self.peek(), Some(Token::RBrace)) {
                    Some(self.parse_add_sub()?)
                } else {
                    None
                };
                (ord, target)
            }
            _ => return Err("Nao e operador d".to_string()),
        };
        self.expect(&Token::RBrace)?;
        self.expect(&Token::LBrace)?;
        let var = match self.next() {
            Some(Token::Ident(ref s)) if s.starts_with('d') && s.len() >= 2 => {
                s[1..].to_string()
            }
            Some(Token::Ident(ref s)) if s == "d" => match self.next() {
                Some(Token::Ident(v)) => v,
                _ => return Err("Variavel de derivacao ausente".to_string()),
            },
            Some(Token::Partial) => match self.next() {
                Some(Token::Ident(v)) => v,
                _ => return Err("Variavel de derivacao parcial ausente".to_string()),
            },
            _ => return Err("Nao e dx".to_string()),
        };
        if order > 1 {
            self.expect(&Token::Caret)?;
            let _ = self.parse_braced_arg()?;
        }
        self.expect(&Token::RBrace)?;
        Ok((var, order, inline_target))
    }

    fn consume_diff_order(&mut self) -> Result<u32, String> {
        if matches!(self.peek(), Some(Token::Caret)) {
            self.pos += 1;
            let ord_expr = self.parse_braced_arg()?;
            if let Expr::Num(n) = ord_expr {
                Ok(n.round().max(1.0) as u32)
            } else {
                Err("Ordem invalida".to_string())
            }
        } else {
            Ok(1)
        }
    }

    fn parse_binom(&mut self) -> Result<Expr, String> {
        self.pos += 1; // Token::Binom
        let n = self.parse_braced_arg()?;
        let k = self.parse_braced_arg()?;
        Ok(Expr::Func("binom".to_string(), vec![n, k]))
    }

    fn parse_sqrt(&mut self) -> Result<Expr, String> {
        self.pos += 1;
        if matches!(self.peek(), Some(Token::LBracket)) {
            self.pos += 1;
            let n = self.parse_add_sub()?;
            self.expect(&Token::RBracket)?;
            let arg = self.parse_braced_arg()?;
            Ok(Expr::Func("sqrt".to_string(), vec![arg, n]))
        } else {
            let arg = self.parse_braced_arg()?;
            Ok(Expr::Func("sqrt".to_string(), vec![arg]))
        }
    }

    fn parse_integral(&mut self) -> Result<Expr, String> {
        self.pos += 1;
        let mut lower = None;
        let mut upper = None;
        for _ in 0..2 {
            if matches!(self.peek(), Some(Token::Ident(s)) if s == "_") {
                self.pos += 1;
                lower = Some(Box::new(self.parse_braced_arg()?));
            } else if matches!(self.peek(), Some(Token::Caret)) {
                self.pos += 1;
                upper = Some(Box::new(self.parse_braced_arg()?));
            }
        }
        let integrand = self.parse_add_sub()?;
        let (clean_integrand, var) = if let Some(v) = self.consume_differential_var() {
            (integrand, v)
        } else if let Some((stripped, v)) = extract_differential_from_integrand(&integrand) {
            (stripped, v)
        } else {
            (integrand, "x".to_string())
        };
        Ok(Expr::Integral {
            expr: Box::new(clean_integrand),
            var,
            lower,
            upper,
        })
    }

    fn consume_differential_var(&mut self) -> Option<String> {
        match self.peek().cloned() {
            Some(Token::Ident(s)) if s.starts_with('d') && s.len() == 2 => {
                self.pos += 1;
                Some(s[1..].to_string())
            }
            Some(Token::Ident(s)) if s == "d" => {
                if let Some(Token::Ident(v)) = self.peek_at(1).cloned() {
                    self.pos += 2;
                    Some(v)
                } else {
                    None
                }
            }
            _ => None,
        }
    }

    fn parse_limit(&mut self) -> Result<Expr, String> {
        self.pos += 1;
        let mut var = "x".to_string();
        let mut target = Expr::Num(0.0);
        let mut dir = LimitDir::Both;
        if matches!(self.peek(), Some(Token::Ident(s)) if s == "_") {
            self.pos += 1;
            let has_brace = matches!(self.peek(), Some(Token::LBrace));
            if has_brace {
                self.pos += 1;
            }
            if let Some(Token::Ident(v)) = self.next() {
                var = v;
            }
            self.expect(&Token::To)?;
            target = self.parse_add_sub()?;
            // Detect optional `^+` / `^-` (or trailing `+`/`-`) before `}`
            if matches!(self.peek(), Some(Token::Caret)) {
                let saved = self.pos;
                self.pos += 1;
                let inner_brace = matches!(self.peek(), Some(Token::LBrace));
                if inner_brace {
                    self.pos += 1;
                }
                match self.peek() {
                    Some(Token::Plus) => {
                        self.pos += 1;
                        dir = LimitDir::Right;
                        if inner_brace {
                            self.expect(&Token::RBrace)?;
                        }
                    }
                    Some(Token::Minus) => {
                        self.pos += 1;
                        dir = LimitDir::Left;
                        if inner_brace {
                            self.expect(&Token::RBrace)?;
                        }
                    }
                    _ => self.pos = saved,
                }
            }
            if has_brace {
                self.expect(&Token::RBrace)?;
            }
        }
        let body = self.parse_add_sub()?;
        Ok(Expr::Limit {
            expr: Box::new(body),
            var,
            target: Box::new(target),
            dir,
        })
    }

    fn parse_bound_op(&mut self) -> Result<(String, Expr, Expr, Expr), String> {
        self.pos += 1;
        let mut var = "i".to_string();
        let mut lower = Expr::Num(1.0);
        let mut upper = Expr::Num(10.0);
        for _ in 0..2 {
            if matches!(self.peek(), Some(Token::Ident(s)) if s == "_") {
                self.pos += 1;
                let has_brace = matches!(self.peek(), Some(Token::LBrace));
                if has_brace {
                    self.pos += 1;
                }
                if let Some(Token::Ident(v)) = self.next() {
                    var = v;
                }
                self.expect(&Token::Eq)?;
                lower = self.parse_add_sub()?;
                if has_brace {
                    self.expect(&Token::RBrace)?;
                }
            } else if matches!(self.peek(), Some(Token::Caret)) {
                self.pos += 1;
                upper = self.parse_braced_arg()?;
            }
        }
        let body = self.parse_add_sub()?;
        Ok((var, lower, upper, body))
    }

    fn parse_sum(&mut self) -> Result<Expr, String> {
        let (var, lower, upper, body) = self.parse_bound_op()?;
        Ok(Expr::Sum {
            expr: Box::new(body),
            var,
            lower: Box::new(lower),
            upper: Box::new(upper),
        })
    }

    fn parse_product(&mut self) -> Result<Expr, String> {
        let (var, lower, upper, body) = self.parse_bound_op()?;
        Ok(Expr::Product {
            expr: Box::new(body),
            var,
            lower: Box::new(lower),
            upper: Box::new(upper),
        })
    }

    fn parse_bracket_matrix_or_vector(&mut self) -> Result<Expr, String> {
        self.pos += 1; // '['
        if matches!(self.peek(), Some(Token::LBracket)) {
            let mut rows = Vec::new();
            loop {
                self.expect(&Token::LBracket)?;
                let mut row = Vec::new();
                loop {
                    row.push(self.parse_add_sub()?);
                    if matches!(self.peek(), Some(Token::Comma)) {
                        self.pos += 1;
                    } else {
                        break;
                    }
                }
                self.expect(&Token::RBracket)?;
                rows.push(row);
                if matches!(self.peek(), Some(Token::Comma)) {
                    self.pos += 1;
                } else {
                    break;
                }
            }
            self.expect(&Token::RBracket)?;
            Ok(Expr::Matrix(rows))
        } else {
            let mut items = Vec::new();
            if !matches!(self.peek(), Some(Token::RBracket)) {
                loop {
                    items.push(self.parse_add_sub()?);
                    if matches!(self.peek(), Some(Token::Comma)) {
                        self.pos += 1;
                    } else {
                        break;
                    }
                }
            }
            self.expect(&Token::RBracket)?;
            if items.len() == 1 {
                Ok(items.into_iter().next().unwrap())
            } else {
                Ok(Expr::Vector(items))
            }
        }
    }

    fn parse_latex_matrix(&mut self, env: &str) -> Result<Expr, String> {
        self.pos += 1; // BeginEnv
        let mut rows = Vec::new();
        let mut current_row = Vec::new();
        while let Some(tok) = self.peek() {
            if matches!(tok, Token::EndEnv(e) if e == env) {
                self.pos += 1;
                break;
            }
            current_row.push(self.parse_add_sub()?);
            match self.peek() {
                Some(Token::Amp) => {
                    self.pos += 1;
                }
                Some(Token::NewlineSep) => {
                    self.pos += 1;
                    if !current_row.is_empty() {
                        rows.push(std::mem::take(&mut current_row));
                    }
                }
                _ => {}
            }
        }
        if !current_row.is_empty() {
            rows.push(current_row);
        }
        let mat = Expr::Matrix(rows);
        if env == "vmatrix" || env == "Vmatrix" {
            Ok(Expr::Func("det".to_string(), vec![mat]))
        } else {
            Ok(mat)
        }
    }

    fn consume_subscript_suffix(&mut self) -> Result<Option<String>, String> {
        if !matches!(self.peek(), Some(Token::Ident(s)) if s == "_") {
            return Ok(None);
        }
        self.pos += 1;
        let sub = self.parse_braced_arg()?;
        let s = match sub {
            Expr::Var(v) => v,
            Expr::Num(n) => {
                if (n - n.round()).abs() < 1e-10 {
                    format!("{}", n.round() as i64)
                } else {
                    n.to_string()
                }
            }
            other => other.to_plain().replace(' ', ""),
        };
        Ok(Some(s))
    }

    fn parse_ident_or_func(&mut self, raw_name: String) -> Result<Expr, String> {
        self.pos += 1;
        let name = normalize_pt_func(&raw_name);

        // Logarithm with explicit base: `\log_2(x)` or `\log_{10} x`
        if name == "log" && matches!(self.peek(), Some(Token::Ident(s)) if s == "_") {
            self.pos += 1;
            let base = self.parse_braced_arg()?;
            let arg = if matches!(self.peek(), Some(Token::LParen)) {
                self.pos += 1;
                let inner = self.parse_add_sub()?;
                self.expect(&Token::RParen)?;
                inner
            } else {
                self.parse_power()?
            };
            return Ok(Expr::Func("log".to_string(), vec![base, arg]));
        }

        // Function call `f(...)`
        if matches!(self.peek(), Some(Token::LParen)) {
            self.pos += 1;
            let mut args = Vec::new();
            if !matches!(self.peek(), Some(Token::RParen)) {
                loop {
                    args.push(self.parse_equation()?);
                    if matches!(self.peek(), Some(Token::Comma)) {
                        self.pos += 1;
                    } else {
                        break;
                    }
                }
            }
            self.expect(&Token::RParen)?;
            return Ok(build_special_or_func(&name, args));
        }

        // Function power before argument: `\sin^2(x)`, `\sin^{-1}(x)` -> `asin(x)`
        if is_prefix_math_func(&name) && matches!(self.peek(), Some(Token::Caret)) {
            self.pos += 1;
            let exp = self.parse_braced_arg()?;
            let arg = if matches!(self.peek(), Some(Token::LParen)) {
                self.pos += 1;
                let inner = self.parse_add_sub()?;
                self.expect(&Token::RParen)?;
                inner
            } else {
                self.parse_power()?
            };
            if matches!(&exp, Expr::Neg(inner) if matches!(inner.as_ref(), Expr::Num(n) if (*n - 1.0).abs() < 1e-10))
                || matches!(&exp, Expr::Num(n) if (*n + 1.0).abs() < 1e-10)
            {
                let inv_name = match name.as_str() {
                    "sin" => Some("asin"),
                    "cos" => Some("acos"),
                    "tan" => Some("atan"),
                    "sinh" => Some("asinh"),
                    "cosh" => Some("acosh"),
                    "tanh" => Some("atanh"),
                    _ => None,
                };
                if let Some(inv) = inv_name {
                    return Ok(Expr::Func(inv.to_string(), vec![arg]));
                }
            }
            return Ok(Expr::pow(Expr::Func(name, vec![arg]), exp));
        }

        // Standard math functions written without parens in LaTeX, e.g. `\sin x` or `\ln 2`
        if is_prefix_math_func(&name) && self.peek().is_some() {
            if let Some(
                Token::Num(_)
                | Token::Ident(_)
                | Token::Pi
                | Token::Frac
                | Token::Sqrt
                | Token::LBrace,
            ) = self.peek()
            {
                let arg = self.parse_power()?;
                return Ok(Expr::Func(name, vec![arg]));
            }
        }

        if name == "e" && !matches!(self.peek(), Some(Token::Ident(s)) if s == "_") {
            return Ok(Expr::Const(MathConst::E));
        }

        // Handle variable subscript like `x_1`, `x_{0}`, `P_{\mathrm{fd}}`
        if let Some(sub) = self.consume_subscript_suffix()? {
            return Ok(Expr::Var(format!("{name}_{sub}")));
        }

        // Multi-letter plain identifiers split into implicit variables when unknown (e.g. `xy` -> `x*y`),
        // except known Greek names or subscripted identifiers like `x_1`.
        if name.len() > 1 && !is_known_symbol(&name) && name.chars().all(|c| c.is_ascii_alphabetic())
        {
            let mut chars = name.chars();
            let first = chars.next().unwrap();
            let mut expr = if first == 'e' {
                Expr::Const(MathConst::E)
            } else {
                Expr::Var(first.to_string())
            };
            for ch in chars {
                let factor = if ch == 'e' {
                    Expr::Const(MathConst::E)
                } else {
                    Expr::Var(ch.to_string())
                };
                expr = Expr::mul(expr, factor);
            }
            return Ok(expr);
        }

        Ok(Expr::Var(name))
    }
}

fn pick_prime_var(expr: &Expr) -> String {
    let vars = expr.free_vars();
    if vars.iter().any(|v| v == "x") {
        "x".to_string()
    } else if vars.len() == 1 && vars[0] != "y" && vars[0] != "f" {
        vars[0].clone()
    } else {
        "x".to_string()
    }
}

fn extract_differential_from_integrand(expr: &Expr) -> Option<(Expr, String)> {
    match expr {
        Expr::Div(num, den) => {
            if let Some((clean_num, var)) = extract_differential_from_factor(num) {
                return Some((Expr::div(clean_num, (**den).clone()), var));
            }
            None
        }
        Expr::Mul(a, b) => {
            if let Some((clean_b, var)) = extract_differential_from_factor(b) {
                return Some((Expr::mul((**a).clone(), clean_b), var));
            }
            None
        }
        _ => None,
    }
}

fn extract_differential_from_factor(expr: &Expr) -> Option<(Expr, String)> {
    match expr {
        Expr::Var(v) if v.starts_with('d') && v.len() == 2 => {
            Some((Expr::Num(1.0), v[1..].to_string()))
        }
        Expr::Mul(a, b) => match b.as_ref() {
            Expr::Var(v) if v.starts_with('d') && v.len() == 2 => {
                Some(((**a).clone(), v[1..].to_string()))
            }
            Expr::Var(v) if matches!(a.as_ref(), Expr::Var(d) if d == "d") => {
                Some((Expr::Num(1.0), v.clone()))
            }
            _ => extract_differential_from_factor(b).map(|(cb, var)| (Expr::mul((**a).clone(), cb), var)),
        },
        _ => None,
    }
}

fn build_special_or_func(name: &str, mut args: Vec<Expr>) -> Expr {
    match name {
        "diff" | "derive" | "d" if args.len() >= 2 => {
            let expr = args.remove(0);
            let var = match args.remove(0) {
                Expr::Var(v) => v,
                _ => "x".to_string(),
            };
            let order = if let Some(Expr::Num(n)) = args.first() {
                n.round().max(1.0) as u32
            } else {
                1
            };
            Expr::Derivative {
                expr: Box::new(expr),
                var,
                order,
            }
        }
        "integrate" | "int" if args.len() == 2 => {
            let expr = args.remove(0);
            let var = match args.remove(0) {
                Expr::Var(v) => v,
                _ => "x".to_string(),
            };
            Expr::Integral {
                expr: Box::new(expr),
                var,
                lower: None,
                upper: None,
            }
        }
        "integrate" | "int" if args.len() == 4 => {
            let expr = args.remove(0);
            let var = match args.remove(0) {
                Expr::Var(v) => v,
                _ => "x".to_string(),
            };
            let lo = args.remove(0);
            let hi = args.remove(0);
            Expr::Integral {
                expr: Box::new(expr),
                var,
                lower: Some(Box::new(lo)),
                upper: Some(Box::new(hi)),
            }
        }
        "limit" | "lim" if args.len() == 3 => {
            let expr = args.remove(0);
            let var = match args.remove(0) {
                Expr::Var(v) => v,
                _ => "x".to_string(),
            };
            let target = args.remove(0);
            Expr::Limit {
                expr: Box::new(expr),
                var,
                target: Box::new(target),
                dir: LimitDir::Both,
            }
        }
        "sum" if args.len() == 4 => {
            let expr = args.remove(0);
            let var = match args.remove(0) {
                Expr::Var(v) => v,
                _ => "i".to_string(),
            };
            let lo = args.remove(0);
            let hi = args.remove(0);
            Expr::Sum {
                expr: Box::new(expr),
                var,
                lower: Box::new(lo),
                upper: Box::new(hi),
            }
        }
        "prod" | "product" if args.len() == 4 => {
            let expr = args.remove(0);
            let var = match args.remove(0) {
                Expr::Var(v) => v,
                _ => "k".to_string(),
            };
            let lo = args.remove(0);
            let hi = args.remove(0);
            Expr::Product {
                expr: Box::new(expr),
                var,
                lower: Box::new(lo),
                upper: Box::new(hi),
            }
        }
        _ => Expr::Func(name.to_string(), args),
    }
}

/// Splits fused OCR identifiers like `tgx`, `senx`, `cosx`, `lnx` into `(func, var)`
/// when `ident` is not itself a known function name and ends with a single-letter variable.
fn split_fused_func_ident(ident: &str) -> Option<(&str, &str)> {
    let lower = ident.to_ascii_lowercase();
    if matches!(
        lower.as_str(),
        "sen" | "tg" | "cotg" | "cossec" | "senh" | "tgh" | "sin" | "cos" | "tan" | "cot"
            | "sec" | "csc" | "sinh" | "cosh" | "tanh" | "asin" | "acos" | "atan" | "asinh"
            | "acosh" | "atanh" | "ln" | "log" | "exp" | "sqrt" | "abs" | "gcd" | "lcm"
    ) {
        return None;
    }
    const PREFIXES: &[&str] = &[
        "cossec", "cotg", "senh", "tgh", "sinh", "cosh", "tanh", "asin", "acos", "atan",
        "sen", "sin", "cos", "tan", "cot", "sec", "csc", "log", "exp", "tg", "ln",
    ];
    for prefix in PREFIXES {
        if ident.len() == prefix.len() + 1 && lower.starts_with(prefix) {
            let suffix = &ident[prefix.len()..];
            if suffix.bytes().all(|b| b.is_ascii_alphabetic()) {
                return Some((&ident[..prefix.len()], suffix));
            }
        }
    }
    None
}

fn normalize_pt_func(name: &str) -> String {
    let lower = name.to_ascii_lowercase();
    match lower.as_str() {
        "sen" => "sin".to_string(),
        "tg" => "tan".to_string(),
        "cotg" => "cot".to_string(),
        "cossec" => "csc".to_string(),
        "arcsen" | "asen" => "asin".to_string(),
        "arccos" => "acos".to_string(),
        "arctg" | "atg" => "atan".to_string(),
        "senh" => "sinh".to_string(),
        "tgh" => "tanh".to_string(),
        "mdc" => "gcd".to_string(),
        "mmc" => "lcm".to_string(),
        "media" => "mean".to_string(),
        "mediana" => "median".to_string(),
        "raiz" => "sqrt".to_string(),
        "sin" | "cos" | "tan" | "cot" | "sec" | "csc" | "asin" | "acos"
        | "atan" | "sinh" | "cosh" | "tanh" | "ln" | "log" | "exp" | "sqrt"
        | "abs" => lower,
        _ => name.to_string(),
    }
}

fn is_prefix_math_func(name: &str) -> bool {
    matches!(
        name,
        "sin"
            | "cos"
            | "tan"
            | "csc"
            | "sec"
            | "cot"
            | "asin"
            | "acos"
            | "atan"
            | "acot"
            | "asec"
            | "acsc"
            | "sinh"
            | "cosh"
            | "tanh"
            | "asinh"
            | "acosh"
            | "atanh"
            | "ln"
            | "log"
            | "log2"
            | "log10"
            | "exp"
            | "sqrt"
            | "cbrt"
            | "abs"
            | "floor"
            | "ceil"
            | "round"
            | "sgn"
            | "sign"
    )
}

fn is_known_symbol(name: &str) -> bool {
    matches!(
        name,
        "theta"
            | "alpha"
            | "beta"
            | "gamma"
            | "delta"
            | "epsilon"
            | "lambda"
            | "mu"
            | "sigma"
            | "tau"
            | "rho"
            | "phi"
            | "psi"
            | "omega"
            | "dx"
            | "dy"
            | "dt"
    ) || name.contains('_')
}

fn is_differential_dx(name: &str, next: Option<&Token>) -> bool {
    (name.starts_with('d') && name.len() == 2)
        || (name == "d" && matches!(next, Some(Token::Ident(_))))
}

#[allow(non_snake_case)]
fn Ok_opt<T>(val: T) -> Option<T> {
    Some(val)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn parses_leqslant_and_geqslant_inequalities() {
        let le = parse_expression(r"x \leqslant 5").expect("should parse \\leqslant");
        assert!(matches!(le, Expr::Inequality(_, InequalityOp::Le, _)));

        let ge = parse_expression(r"2x - 1 \geqslant 3").expect("should parse \\geqslant");
        assert!(matches!(ge, Expr::Inequality(_, InequalityOp::Ge, _)));
    }

    #[test]
    fn parses_aligned_align_and_gather_systems() {
        let aligned = parse_expression(r"\begin{aligned} x + y = 3 \\ x - y = 1 \end{aligned}")
            .expect("should parse aligned");
        match aligned {
            Expr::System(eqs) => assert_eq!(eqs.len(), 2),
            other => panic!("expected System, got {other:?}"),
        }

        let align = parse_expression(r"\begin{align} x = 1 \\ y = 2 \end{align}")
            .expect("should parse align");
        match align {
            Expr::System(eqs) => assert_eq!(eqs.len(), 2),
            other => panic!("expected System, got {other:?}"),
        }

        let gather = parse_expression(r"\begin{gather} x > 0 \\ y < 5 \end{gather}")
            .expect("should parse gather");
        match gather {
            Expr::System(eqs) => assert_eq!(eqs.len(), 2),
            other => panic!("expected System, got {other:?}"),
        }
    }

    #[test]
    fn parses_comma_separated_system() {
        let sys = parse_expression("x + y = 3, x - y = 1").expect("should parse comma system");
        match sys {
            Expr::System(eqs) => assert_eq!(eqs.len(), 2),
            other => panic!("expected System, got {other:?}"),
        }
    }

    #[test]
    fn parses_integral_with_leibniz_nth_order_derivatives_and_dx() {
        let expr = parse_expression(
            r"\int_2^3 (\frac{dy}{dx} \cdot \frac{y}{x} + \frac{d^2y}{dx^2} \frac{y^2}{x^2}) dx",
        )
        .expect("should parse integral with Leibniz derivatives and dx");

        match expr {
            Expr::Integral {
                expr: integrand,
                var,
                lower,
                upper,
            } => {
                assert_eq!(var, "x");
                assert_eq!(lower.as_deref(), Some(&Expr::Num(2.0)));
                assert_eq!(upper.as_deref(), Some(&Expr::Num(3.0)));
                let debug_str = format!("{integrand:?}");
                assert!(
                    !debug_str.contains("Var(\"dx\")"),
                    "dx should be stripped as differential, got: {debug_str}"
                );
                assert!(
                    debug_str.contains("Derivative { expr: Var(\"y\"), var: \"x\", order: 1 }"),
                    "expected first-order derivative dy/dx, got: {debug_str}"
                );
                assert!(
                    debug_str.contains("Derivative { expr: Var(\"y\"), var: \"x\", order: 2 }"),
                    "expected second-order derivative d^2y/dx^2, got: {debug_str}"
                );
            }
            other => panic!("expected Integral, got {other:?}"),
        }
    }

    #[test]
    fn parses_nth_order_leibniz_derivatives() {
        let d3 = parse_expression(r"\frac{d^3(x^4)}{dx^3}")
            .expect("should parse \\frac{d^3(x^4)}{dx^3}");
        assert!(matches!(
            d3,
            Expr::Derivative {
                ref var,
                order: 3,
                ..
            } if var == "x"
        ));

        let d2_op = parse_expression(r"\frac{d^2}{dx^2}(x^3)")
            .expect("should parse \\frac{d^2}{dx^2}(x^3)");
        assert!(matches!(
            d2_op,
            Expr::Derivative {
                ref var,
                order: 2,
                ..
            } if var == "x"
        ));
    }
}
