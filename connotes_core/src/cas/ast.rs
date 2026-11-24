use serde::{Deserialize, Serialize};
use std::collections::BTreeSet;

/// Angular unit mode for trigonometric evaluations.
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum AngleMode {
    Rad,
    Deg,
}

impl Default for AngleMode {
    fn default() -> Self {
        Self::Rad
    }
}

/// Requested CAS operation.
#[derive(Debug, Clone, Copy, Serialize, Deserialize, PartialEq, Eq)]
#[serde(rename_all = "lowercase")]
pub enum CasOperation {
    Auto,
    Solve,
    Simplify,
    Differentiate,
    Integrate,
    Limit,
    Evaluate,
    Factor,
    Expand,
}

impl Default for CasOperation {
    fn default() -> Self {
        Self::Auto
    }
}

/// Inequality comparison operators.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum InequalityOp {
    Lt,
    Le,
    Gt,
    Ge,
}

impl InequalityOp {
    pub fn latex(self) -> &'static str {
        match self {
            Self::Lt => "<",
            Self::Le => r"\le",
            Self::Gt => ">",
            Self::Ge => r"\ge",
        }
    }

    pub fn plain(self) -> &'static str {
        match self {
            Self::Lt => "<",
            Self::Le => "<=",
            Self::Gt => ">",
            Self::Ge => ">=",
        }
    }

    pub fn is_inclusive(self) -> bool {
        matches!(self, Self::Le | Self::Ge)
    }
}

/// Direction for limits.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum LimitDir {
    Both,
    Left,
    Right,
}

/// Mathematical constants.
#[derive(Debug, Clone, Copy, PartialEq, Eq)]
pub enum MathConst {
    Pi,
    E,
    Inf,
}

/// Symbolic AST for expressions, equations, inequalities, calculus operators, matrices, and systems.
#[derive(Debug, Clone, PartialEq)]
pub enum Expr {
    Num(f64),
    Const(MathConst),
    Var(String),
    Neg(Box<Expr>),
    /// Explicit degree marker (`30°` or `30^\circ`), always evaluated in degrees.
    Deg(Box<Expr>),
    Add(Box<Expr>, Box<Expr>),
    Sub(Box<Expr>, Box<Expr>),
    Mul(Box<Expr>, Box<Expr>),
    Div(Box<Expr>, Box<Expr>),
    Pow(Box<Expr>, Box<Expr>),
    Func(String, Vec<Expr>),
    Equation(Box<Expr>, Box<Expr>),
    Inequality(Box<Expr>, InequalityOp, Box<Expr>),
    System(Vec<Expr>),
    Derivative {
        expr: Box<Expr>,
        var: String,
        order: u32,
    },
    Integral {
        expr: Box<Expr>,
        var: String,
        lower: Option<Box<Expr>>,
        upper: Option<Box<Expr>>,
    },
    Limit {
        expr: Box<Expr>,
        var: String,
        target: Box<Expr>,
        dir: LimitDir,
    },
    Sum {
        expr: Box<Expr>,
        var: String,
        lower: Box<Expr>,
        upper: Box<Expr>,
    },
    Product {
        expr: Box<Expr>,
        var: String,
        lower: Box<Expr>,
        upper: Box<Expr>,
    },
    Matrix(Vec<Vec<Expr>>),
    Vector(Vec<Expr>),
}

impl Expr {
    pub fn num(v: f64) -> Self {
        if v.abs() < 1e-14 {
            Self::Num(0.0)
        } else {
            Self::Num(v)
        }
    }

    pub fn add(a: Expr, b: Expr) -> Self {
        Self::Add(Box::new(a), Box::new(b))
    }

    pub fn sub(a: Expr, b: Expr) -> Self {
        Self::Sub(Box::new(a), Box::new(b))
    }

    pub fn mul(a: Expr, b: Expr) -> Self {
        Self::Mul(Box::new(a), Box::new(b))
    }

    pub fn div(a: Expr, b: Expr) -> Self {
        Self::Div(Box::new(a), Box::new(b))
    }

    pub fn pow(a: Expr, b: Expr) -> Self {
        Self::Pow(Box::new(a), Box::new(b))
    }

    pub fn neg(a: Expr) -> Self {
        Self::Neg(Box::new(a))
    }

    pub fn contains_var(&self, target: &str) -> bool {
        match self {
            Expr::Num(_) | Expr::Const(_) => false,
            Expr::Var(v) => v == target,
            Expr::Neg(a) | Expr::Deg(a) => a.contains_var(target),
            Expr::Add(a, b)
            | Expr::Sub(a, b)
            | Expr::Mul(a, b)
            | Expr::Div(a, b)
            | Expr::Pow(a, b)
            | Expr::Equation(a, b)
            | Expr::Inequality(a, _, b) => a.contains_var(target) || b.contains_var(target),
            Expr::Func(_, args) | Expr::Vector(args) | Expr::System(args) => {
                args.iter().any(|x| x.contains_var(target))
            }
            Expr::Derivative { expr, .. } => expr.contains_var(target),
            Expr::Integral {
                expr,
                var,
                lower,
                upper,
            } => {
                (var != target && expr.contains_var(target))
                    || lower.as_ref().is_some_and(|l| l.contains_var(target))
                    || upper.as_ref().is_some_and(|u| u.contains_var(target))
            }
            Expr::Limit {
                expr,
                var,
                target: t,
                ..
            } => (var != target && expr.contains_var(target)) || t.contains_var(target),
            Expr::Sum {
                expr,
                var,
                lower,
                upper,
            }
            | Expr::Product {
                expr,
                var,
                lower,
                upper,
            } => {
                (var != target && expr.contains_var(target))
                    || lower.contains_var(target)
                    || upper.contains_var(target)
            }
            Expr::Matrix(rows) => rows.iter().any(|r| r.iter().any(|c| c.contains_var(target))),
        }
    }

    pub fn contains_deg(&self) -> bool {
        match self {
            Expr::Deg(_) => true,
            Expr::Num(_) | Expr::Const(_) | Expr::Var(_) => false,
            Expr::Neg(a) => a.contains_deg(),
            Expr::Add(a, b)
            | Expr::Sub(a, b)
            | Expr::Mul(a, b)
            | Expr::Div(a, b)
            | Expr::Pow(a, b)
            | Expr::Equation(a, b)
            | Expr::Inequality(a, _, b) => a.contains_deg() || b.contains_deg(),
            Expr::Func(_, args) | Expr::Vector(args) | Expr::System(args) => {
                args.iter().any(|x| x.contains_deg())
            }
            Expr::Derivative { expr, .. } => expr.contains_deg(),
            Expr::Integral {
                expr,
                lower,
                upper,
                ..
            } => {
                expr.contains_deg()
                    || lower.as_ref().is_some_and(|l| l.contains_deg())
                    || upper.as_ref().is_some_and(|u| u.contains_deg())
            }
            Expr::Limit { expr, target, .. } => expr.contains_deg() || target.contains_deg(),
            Expr::Sum {
                expr,
                lower,
                upper,
                ..
            }
            | Expr::Product {
                expr,
                lower,
                upper,
                ..
            } => expr.contains_deg() || lower.contains_deg() || upper.contains_deg(),
            Expr::Matrix(rows) => rows.iter().any(|r| r.iter().any(|c| c.contains_deg())),
        }
    }

    pub fn free_vars(&self) -> Vec<String> {
        let mut set = BTreeSet::new();
        self.collect_vars(&mut set);
        set.into_iter().collect()
    }

    fn collect_vars(&self, set: &mut BTreeSet<String>) {
        match self {
            Expr::Num(_) | Expr::Const(_) => {}
            Expr::Var(v) => {
                set.insert(v.clone());
            }
            Expr::Neg(a) | Expr::Deg(a) => a.collect_vars(set),
            Expr::Add(a, b)
            | Expr::Sub(a, b)
            | Expr::Mul(a, b)
            | Expr::Div(a, b)
            | Expr::Pow(a, b)
            | Expr::Equation(a, b)
            | Expr::Inequality(a, _, b) => {
                a.collect_vars(set);
                b.collect_vars(set);
            }
            Expr::Func(_, args) | Expr::Vector(args) | Expr::System(args) => {
                for a in args {
                    a.collect_vars(set);
                }
            }
            Expr::Derivative { expr, .. } => expr.collect_vars(set),
            Expr::Integral {
                expr,
                var,
                lower,
                upper,
            } => {
                let mut inner = BTreeSet::new();
                expr.collect_vars(&mut inner);
                inner.remove(var);
                set.extend(inner);
                if let Some(l) = lower {
                    l.collect_vars(set);
                }
                if let Some(u) = upper {
                    u.collect_vars(set);
                }
            }
            Expr::Limit {
                expr, var, target, ..
            } => {
                let mut inner = BTreeSet::new();
                expr.collect_vars(&mut inner);
                inner.remove(var);
                set.extend(inner);
                target.collect_vars(set);
            }
            Expr::Sum {
                expr,
                var,
                lower,
                upper,
            }
            | Expr::Product {
                expr,
                var,
                lower,
                upper,
            } => {
                let mut inner = BTreeSet::new();
                expr.collect_vars(&mut inner);
                inner.remove(var);
                set.extend(inner);
                lower.collect_vars(set);
                upper.collect_vars(set);
            }
            Expr::Matrix(rows) => {
                for r in rows {
                    for c in r {
                        c.collect_vars(set);
                    }
                }
            }
        }
    }

    pub fn substitute(&self, target: &str, replacement: &Expr) -> Expr {
        match self {
            Expr::Num(_) | Expr::Const(_) => self.clone(),
            Expr::Var(v) => {
                if v == target {
                    replacement.clone()
                } else {
                    self.clone()
                }
            }
            Expr::Neg(a) => Expr::Neg(Box::new(a.substitute(target, replacement))),
            Expr::Deg(a) => Expr::Deg(Box::new(a.substitute(target, replacement))),
            Expr::Add(a, b) => Expr::add(
                a.substitute(target, replacement),
                b.substitute(target, replacement),
            ),
            Expr::Sub(a, b) => Expr::sub(
                a.substitute(target, replacement),
                b.substitute(target, replacement),
            ),
            Expr::Mul(a, b) => Expr::mul(
                a.substitute(target, replacement),
                b.substitute(target, replacement),
            ),
            Expr::Div(a, b) => Expr::div(
                a.substitute(target, replacement),
                b.substitute(target, replacement),
            ),
            Expr::Pow(a, b) => Expr::pow(
                a.substitute(target, replacement),
                b.substitute(target, replacement),
            ),
            Expr::Func(name, args) => Expr::Func(
                name.clone(),
                args.iter()
                    .map(|a| a.substitute(target, replacement))
                    .collect(),
            ),
            Expr::Equation(a, b) => Expr::Equation(
                Box::new(a.substitute(target, replacement)),
                Box::new(b.substitute(target, replacement)),
            ),
            Expr::Inequality(a, op, b) => Expr::Inequality(
                Box::new(a.substitute(target, replacement)),
                *op,
                Box::new(b.substitute(target, replacement)),
            ),
            Expr::System(eqs) => Expr::System(
                eqs.iter()
                    .map(|e| e.substitute(target, replacement))
                    .collect(),
            ),
            Expr::Derivative { expr, var, order } => Expr::Derivative {
                expr: Box::new(if var == target {
                    *expr.clone()
                } else {
                    expr.substitute(target, replacement)
                }),
                var: var.clone(),
                order: *order,
            },
            Expr::Integral {
                expr,
                var,
                lower,
                upper,
            } => Expr::Integral {
                expr: Box::new(if var == target {
                    *expr.clone()
                } else {
                    expr.substitute(target, replacement)
                }),
                var: var.clone(),
                lower: lower
                    .as_ref()
                    .map(|l| Box::new(l.substitute(target, replacement))),
                upper: upper
                    .as_ref()
                    .map(|u| Box::new(u.substitute(target, replacement))),
            },
            Expr::Limit {
                expr,
                var,
                target: lim_t,
                dir,
            } => Expr::Limit {
                expr: Box::new(if var == target {
                    *expr.clone()
                } else {
                    expr.substitute(target, replacement)
                }),
                var: var.clone(),
                target: Box::new(lim_t.substitute(target, replacement)),
                dir: *dir,
            },
            Expr::Sum {
                expr,
                var,
                lower,
                upper,
            } => Expr::Sum {
                expr: Box::new(if var == target {
                    *expr.clone()
                } else {
                    expr.substitute(target, replacement)
                }),
                var: var.clone(),
                lower: Box::new(lower.substitute(target, replacement)),
                upper: Box::new(upper.substitute(target, replacement)),
            },
            Expr::Product {
                expr,
                var,
                lower,
                upper,
            } => Expr::Product {
                expr: Box::new(if var == target {
                    *expr.clone()
                } else {
                    expr.substitute(target, replacement)
                }),
                var: var.clone(),
                lower: Box::new(lower.substitute(target, replacement)),
                upper: Box::new(upper.substitute(target, replacement)),
            },
            Expr::Matrix(rows) => Expr::Matrix(
                rows.iter()
                    .map(|r| r.iter().map(|c| c.substitute(target, replacement)).collect())
                    .collect(),
            ),
            Expr::Vector(items) => Expr::Vector(
                items
                    .iter()
                    .map(|c| c.substitute(target, replacement))
                    .collect(),
            ),
        }
    }

    fn prec(&self) -> u8 {
        match self {
            Expr::System(_) => 0,
            Expr::Equation(_, _) | Expr::Inequality(_, _, _) => 1,
            Expr::Add(_, _) | Expr::Sub(_, _) => 2,
            Expr::Mul(_, _) | Expr::Div(_, _) => 3,
            Expr::Neg(_) => 4,
            Expr::Pow(_, _) | Expr::Deg(_) => 5,
            _ => 6,
        }
    }

    pub fn to_latex(&self) -> String {
        match self {
            Expr::Num(n) => format_clean_float(*n),
            Expr::Const(MathConst::Pi) => r"\pi".to_string(),
            Expr::Const(MathConst::E) => "e".to_string(),
            Expr::Const(MathConst::Inf) => r"\infty".to_string(),
            Expr::Var(v) => format_var_latex(v),
            Expr::Neg(a) => {
                let s = a.to_latex();
                if a.prec() < 4 {
                    format!("-({s})")
                } else {
                    format!("-{s}")
                }
            }
            Expr::Deg(a) => {
                let s = a.to_latex();
                if a.prec() < 5 {
                    format!("({s})^\\circ")
                } else {
                    format!("{s}^\\circ")
                }
            }
            Expr::Add(a, b) => {
                let ls = a.to_latex();
                let rs = b.to_latex();
                if let Some(rest) = rs.strip_prefix('-') {
                    format!("{ls} - {rest}")
                } else {
                    format!("{ls} + {rs}")
                }
            }
            Expr::Sub(a, b) => {
                let ls = a.to_latex();
                let rs = wrap_if_lower_prec(b, 3);
                format!("{ls} - {rs}")
            }
            Expr::Mul(a, b) => format_mul_latex(a, b),
            Expr::Div(a, b) => format!(r"\frac{{{}}}{{{}}}", a.to_latex(), b.to_latex()),
            Expr::Pow(a, b) => {
                let base = match a.as_ref() {
                    Expr::Num(n) if *n < 0.0 => format!("({})", a.to_latex()),
                    Expr::Neg(_) | Expr::Add(_, _) | Expr::Sub(_, _) | Expr::Mul(_, _) | Expr::Div(_, _) | Expr::Pow(_, _) => {
                        format!("({})", a.to_latex())
                    }
                    _ => a.to_latex(),
                };
                format!("{base}^{{{}}}", b.to_latex())
            }
            Expr::Func(name, args) => format_func_latex(name, args),
            Expr::Equation(a, b) => format!("{} = {}", a.to_latex(), b.to_latex()),
            Expr::Inequality(a, op, b) => {
                format!("{} {} {}", a.to_latex(), op.latex(), b.to_latex())
            }
            Expr::System(eqs) => {
                let body: Vec<String> = eqs.iter().map(|e| e.to_latex()).collect();
                format!(r"\begin{{cases}} {} \end{{cases}}", body.join(r" \\ "))
            }
            Expr::Derivative { expr, var, order } => {
                if *order == 1 {
                    format!(r"\frac{{d}}{{d{}}} \left({}\right)", format_var_latex(var), expr.to_latex())
                } else {
                    format!(
                        r"\frac{{d^{{{order}}}}}{{d{}^{{{order}}}}} \left({}\right)",
                        format_var_latex(var),
                        expr.to_latex()
                    )
                }
            }
            Expr::Integral {
                expr,
                var,
                lower,
                upper,
            } => match (lower, upper) {
                (Some(l), Some(u)) => format!(
                    r"\int_{{{}}}^{{{}}} {} \, d{}",
                    l.to_latex(),
                    u.to_latex(),
                    expr.to_latex(),
                    format_var_latex(var)
                ),
                _ => format!(
                    r"\int {} \, d{}",
                    expr.to_latex(),
                    format_var_latex(var)
                ),
            },
            Expr::Limit {
                expr,
                var,
                target,
                dir,
            } => {
                let suffix = match dir {
                    LimitDir::Both => "",
                    LimitDir::Left => "^-",
                    LimitDir::Right => "^+",
                };
                format!(
                    r"\lim_{{{} \to {}{suffix}}} {}",
                    format_var_latex(var),
                    target.to_latex(),
                    expr.to_latex()
                )
            }
            Expr::Sum {
                expr,
                var,
                lower,
                upper,
            } => format!(
                r"\sum_{{{}={}}}^{{{}}} {}",
                format_var_latex(var),
                lower.to_latex(),
                upper.to_latex(),
                expr.to_latex()
            ),
            Expr::Product {
                expr,
                var,
                lower,
                upper,
            } => format!(
                r"\prod_{{{}={}}}^{{{}}} {}",
                format_var_latex(var),
                lower.to_latex(),
                upper.to_latex(),
                expr.to_latex()
            ),
            Expr::Matrix(rows) => {
                let row_strs: Vec<String> = rows
                    .iter()
                    .map(|r| {
                        r.iter()
                            .map(|c| c.to_latex())
                            .collect::<Vec<_>>()
                            .join(" & ")
                    })
                    .collect();
                format!(r"\begin{{pmatrix}} {} \end{{pmatrix}}", row_strs.join(r" \\ "))
            }
            Expr::Vector(items) => {
                let inner: Vec<String> = items.iter().map(|c| c.to_latex()).collect();
                format!(r"\left[ {} \right]", inner.join(", "))
            }
        }
    }

    pub fn to_plain(&self) -> String {
        match self {
            Expr::Num(n) => format_clean_float(*n),
            Expr::Const(MathConst::Pi) => "pi".to_string(),
            Expr::Const(MathConst::E) => "e".to_string(),
            Expr::Const(MathConst::Inf) => "inf".to_string(),
            Expr::Var(v) => v.clone(),
            Expr::Neg(a) => {
                if a.prec() < 4 {
                    format!("-({})", a.to_plain())
                } else {
                    format!("-{}", a.to_plain())
                }
            }
            Expr::Deg(a) => format!("{}°", a.to_plain()),
            Expr::Add(a, b) => format!("{} + {}", a.to_plain(), b.to_plain()),
            Expr::Sub(a, b) => {
                let rs = if b.prec() <= 2 {
                    format!("({})", b.to_plain())
                } else {
                    b.to_plain()
                };
                format!("{} - {rs}", a.to_plain())
            }
            Expr::Mul(a, b) => {
                let ls = if a.prec() < 3 {
                    format!("({})", a.to_plain())
                } else {
                    a.to_plain()
                };
                let rs = if b.prec() < 3 {
                    format!("({})", b.to_plain())
                } else {
                    b.to_plain()
                };
                format!("{ls}*{rs}")
            }
            Expr::Div(a, b) => {
                let ls = if a.prec() < 3 {
                    format!("({})", a.to_plain())
                } else {
                    a.to_plain()
                };
                let rs = if b.prec() <= 3 {
                    format!("({})", b.to_plain())
                } else {
                    b.to_plain()
                };
                format!("{ls}/{rs}")
            }
            Expr::Pow(a, b) => {
                let ls = if a.prec() <= 4 {
                    format!("({})", a.to_plain())
                } else {
                    a.to_plain()
                };
                let rs = if b.prec() < 5 {
                    format!("({})", b.to_plain())
                } else {
                    b.to_plain()
                };
                format!("{ls}^{rs}")
            }
            Expr::Func(name, args) => {
                let inner: Vec<String> = args.iter().map(|x| x.to_plain()).collect();
                format!("{name}({})", inner.join(", "))
            }
            Expr::Equation(a, b) => format!("{} = {}", a.to_plain(), b.to_plain()),
            Expr::Inequality(a, op, b) => {
                format!("{} {} {}", a.to_plain(), op.plain(), b.to_plain())
            }
            Expr::System(eqs) => eqs
                .iter()
                .map(|e| e.to_plain())
                .collect::<Vec<_>>()
                .join("; "),
            Expr::Derivative { expr, var, order } => {
                if *order == 1 {
                    format!("diff({}, {var})", expr.to_plain())
                } else {
                    format!("diff({}, {var}, {order})", expr.to_plain())
                }
            }
            Expr::Integral {
                expr,
                var,
                lower,
                upper,
            } => match (lower, upper) {
                (Some(l), Some(u)) => {
                    format!("integrate({}, {var}, {}, {})", expr.to_plain(), l.to_plain(), u.to_plain())
                }
                _ => format!("integrate({}, {var})", expr.to_plain()),
            },
            Expr::Limit {
                expr,
                var,
                target,
                dir,
            } => {
                let d = match dir {
                    LimitDir::Both => "",
                    LimitDir::Left => "-",
                    LimitDir::Right => "+",
                };
                format!("limit({}, {var}, {}{d})", expr.to_plain(), target.to_plain())
            }
            Expr::Sum {
                expr,
                var,
                lower,
                upper,
            } => format!(
                "sum({}, {var}, {}, {})",
                expr.to_plain(),
                lower.to_plain(),
                upper.to_plain()
            ),
            Expr::Product {
                expr,
                var,
                lower,
                upper,
            } => format!(
                "prod({}, {var}, {}, {})",
                expr.to_plain(),
                lower.to_plain(),
                upper.to_plain()
            ),
            Expr::Matrix(rows) => {
                let row_strs: Vec<String> = rows
                    .iter()
                    .map(|r| {
                        format!(
                            "[{}]",
                            r.iter().map(|c| c.to_plain()).collect::<Vec<_>>().join(", ")
                        )
                    })
                    .collect();
                format!("[{}]", row_strs.join(", "))
            }
            Expr::Vector(items) => {
                let inner: Vec<String> = items.iter().map(|c| c.to_plain()).collect();
                format!("[{}]", inner.join(", "))
            }
        }
    }
}

fn wrap_if_lower_prec(e: &Expr, min_prec: u8) -> String {
    let s = e.to_latex();
    if e.prec() < min_prec || matches!(e, Expr::Neg(_)) {
        format!("({s})")
    } else {
        s
    }
}

fn format_mul_latex(a: &Expr, b: &Expr) -> String {
    if matches!(a, Expr::Num(n) if (*n - -1.0).abs() < 1e-12) {
        let rs = wrap_if_lower_prec(b, 3);
        return format!("-{rs}");
    }
    let ls = wrap_if_lower_prec(a, 3);
    let rs = wrap_if_lower_prec(b, 3);
    let implicit_ok = matches!(
        b,
        Expr::Var(_)
            | Expr::Const(_)
            | Expr::Func(_, _)
            | Expr::Pow(_, _)
            | Expr::Add(_, _)
            | Expr::Sub(_, _)
    ) && !matches!(a, Expr::Var(_) if matches!(b, Expr::Num(_)));

    if matches!(a, Expr::Num(_)) && matches!(b, Expr::Num(_)) {
        format!(r"{ls} \cdot {rs}")
    } else if implicit_ok && matches!(a, Expr::Num(_) | Expr::Const(_) | Expr::Var(_)) {
        format!("{ls}{rs}")
    } else {
        format!(r"{ls} \cdot {rs}")
    }
}

fn format_func_latex(name: &str, args: &[Expr]) -> String {
    match name {
        "sqrt" if args.len() == 1 => format!(r"\sqrt{{{}}}", args[0].to_latex()),
        "sqrt" if args.len() == 2 => {
            format!(r"\sqrt[{}]{{{}}}", args[1].to_latex(), args[0].to_latex())
        }
        "cbrt" if args.len() == 1 => format!(r"\sqrt[3]{{{}}}", args[0].to_latex()),
        "abs" if args.len() == 1 => format!(r"\left|{}\right|", args[0].to_latex()),
        "floor" if args.len() == 1 => format!(r"\lfloor {} \rfloor", args[0].to_latex()),
        "ceil" if args.len() == 1 => format!(r"\lceil {} \rceil", args[0].to_latex()),
        "conj" if args.len() == 1 => format!(r"\overline{{{}}}", args[0].to_latex()),
        "binom" | "ncr" if args.len() == 2 => {
            format!(r"\binom{{{}}}{{{}}}", args[0].to_latex(), args[1].to_latex())
        }
        "factorial" if args.len() == 1 => {
            let arg = &args[0];
            if arg.prec() < 5 {
                format!("({})!", arg.to_latex())
            } else {
                format!("{}!", arg.to_latex())
            }
        }
        "log" if args.len() == 2 => {
            format!(r"\log_{{{}}}\left({}\right)", args[0].to_latex(), args[1].to_latex())
        }
        "log2" if args.len() == 1 => {
            format!(r"\log_2\left({}\right)", args[0].to_latex())
        }
        "sin" | "cos" | "tan" | "csc" | "sec" | "cot" | "sinh" | "cosh" | "tanh" | "ln"
        | "log" => {
            let inner: Vec<String> = args.iter().map(|a| a.to_latex()).collect();
            format!(r"\{name}\left({}\right)", inner.join(", "))
        }
        "asin" => format!(r"\arcsin\left({}\right)", args.first().map(|a| a.to_latex()).unwrap_or_default()),
        "acos" => format!(r"\arccos\left({}\right)", args.first().map(|a| a.to_latex()).unwrap_or_default()),
        "atan" => format!(r"\arctan\left({}\right)", args.first().map(|a| a.to_latex()).unwrap_or_default()),
        "exp" if args.len() == 1 => format!("e^{{{}}}", args[0].to_latex()),
        _ => {
            let inner: Vec<String> = args.iter().map(|a| a.to_latex()).collect();
            format!(r"\operatorname{{{}}}\left({}\right)", name, inner.join(", "))
        }
    }
}

fn format_var_latex(v: &str) -> String {
    if let Some((base, sub)) = v.split_once('_') {
        let base_tex = format_var_latex(base);
        let sub_tex = if sub.len() > 1 && sub.chars().all(|c| c.is_ascii_alphabetic()) {
            format!(r"\mathrm{{{sub}}}")
        } else {
            sub.to_string()
        };
        return format!("{base_tex}_{{{sub_tex}}}");
    }
    match v {
        "theta" => r"\theta".to_string(),
        "alpha" => r"\alpha".to_string(),
        "beta" => r"\beta".to_string(),
        "gamma" => r"\gamma".to_string(),
        "delta" => r"\delta".to_string(),
        "epsilon" => r"\epsilon".to_string(),
        "lambda" => r"\lambda".to_string(),
        "mu" => r"\mu".to_string(),
        "sigma" => r"\sigma".to_string(),
        "tau" => r"\tau".to_string(),
        "rho" => r"\rho".to_string(),
        "phi" => r"\phi".to_string(),
        "psi" => r"\psi".to_string(),
        "omega" => r"\omega".to_string(),
        _ => v.to_string(),
    }
}

pub fn format_clean_float(v: f64) -> String {
    if v.is_nan() {
        return "NaN".to_string();
    }
    if v.is_infinite() {
        return if v.is_sign_positive() {
            r"\infty".to_string()
        } else {
            r"-\infty".to_string()
        };
    }
    let val = if v.abs() < 1e-12 { 0.0 } else { v };
    let rounded = val.round();
    if (val - rounded).abs() < 1e-10 && rounded.abs() < 1e14 {
        return format!("{}", rounded as i64);
    }
    let s = format!("{val:.6}");
    let trimmed = s.trim_end_matches('0').trim_end_matches('.');
    if trimmed == "-0" {
        "0".to_string()
    } else {
        trimmed.to_string()
    }
}
