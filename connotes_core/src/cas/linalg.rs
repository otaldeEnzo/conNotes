use std::collections::{BTreeSet, HashMap};
use std::f64::consts::PI;

use super::algebra::simplify_quiet;
use super::ast::{format_clean_float, AngleMode, Expr};
use super::complex::{format_complex_string, poly_roots_complex};
use super::numeric::eval_expr;
use super::steps::StepRecorder;

#[derive(Debug, Clone)]
pub struct CasLinalgResult {
    pub latex: String,
    pub plain: String,
    pub numeric_value: Option<String>,
}

/// Evaluates matrix/vector functions, matrix arithmetic, and linear equation systems.
pub fn try_evaluate_linalg(
    expr: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Option<Result<CasLinalgResult, String>> {
    match expr {
        Expr::System(eqs) => Some(solve_linear_system(eqs, angle_mode, steps)),
        Expr::Matrix(_) => {
            steps.push("Matriz", expr.to_latex(), "Representacao matricial");
            Some(Ok(CasLinalgResult {
                latex: expr.to_latex(),
                plain: expr.to_plain(),
                numeric_value: None,
            }))
        }
        Expr::Add(a, b) if is_matrix_expr(a) && is_matrix_expr(b) => {
            Some(eval_matrix_binary(a, b, '+', angle_mode, steps))
        }
        Expr::Sub(a, b) if is_matrix_expr(a) && is_matrix_expr(b) => {
            Some(eval_matrix_binary(a, b, '-', angle_mode, steps))
        }
        Expr::Mul(a, b) if is_matrix_expr(a) && is_matrix_expr(b) => {
            Some(eval_matrix_binary(a, b, '*', angle_mode, steps))
        }
        Expr::Mul(a, b) if is_matrix_expr(a) && !is_matrix_expr(b) && !is_vector_expr(b) => {
            Some(eval_matrix_scalar(a, b, angle_mode, steps))
        }
        Expr::Mul(a, b) if !is_matrix_expr(a) && !is_vector_expr(a) && is_matrix_expr(b) => {
            Some(eval_matrix_scalar(b, a, angle_mode, steps))
        }
        Expr::Pow(a, exp) if is_matrix_expr(a) => {
            Some(eval_matrix_power(a, exp, angle_mode, steps))
        }
        Expr::Add(a, b) if is_vector_expr(a) && is_vector_expr(b) => {
            Some(eval_vector_binary(a, b, '+', angle_mode, steps))
        }
        Expr::Sub(a, b) if is_vector_expr(a) && is_vector_expr(b) => {
            Some(eval_vector_binary(a, b, '-', angle_mode, steps))
        }
        Expr::Mul(a, b) if is_vector_expr(a) && !is_vector_expr(b) && !is_matrix_expr(b) => {
            Some(eval_vector_scalar(a, b, angle_mode, steps))
        }
        Expr::Mul(a, b) if !is_vector_expr(a) && !is_matrix_expr(a) && is_vector_expr(b) => {
            Some(eval_vector_scalar(b, a, angle_mode, steps))
        }
        Expr::Func(name, args) => match name.as_str() {
            "det" if args.len() == 1 => Some(eval_det(&args[0], angle_mode, steps)),
            "abs" if args.len() == 1 && is_matrix_expr(&args[0]) => {
                Some(eval_det(&args[0], angle_mode, steps))
            }
            "inv" if args.len() == 1 => Some(eval_inv(&args[0], angle_mode, steps)),
            "transpose" | "T" if args.len() == 1 => Some(eval_transpose(&args[0], angle_mode, steps)),
            "trace" | "tr" if args.len() == 1 => Some(eval_trace(&args[0], angle_mode, steps)),
            "rref" if args.len() == 1 => Some(eval_rref(&args[0], angle_mode, steps)),
            "rank" | "posto" if args.len() == 1 => Some(eval_rank(&args[0], angle_mode, steps)),
            "eigenvalues" | "eig" if args.len() == 1 => {
                Some(eval_eigenvalues(&args[0], angle_mode, steps))
            }
            "dot" if args.len() == 2 => Some(eval_dot(&args[0], &args[1], angle_mode, steps)),
            "cross" if args.len() == 2 => Some(eval_cross(&args[0], &args[1], angle_mode, steps)),
            "norm" if args.len() == 1 => Some(eval_norm(&args[0], angle_mode, steps)),
            "angle" | "angulo" if args.len() == 2 => {
                Some(eval_vector_angle(&args[0], &args[1], angle_mode, steps))
            }
            _ => None,
        },
        Expr::Neg(inner) => try_evaluate_linalg(inner, angle_mode, steps).map(|res| {
            res.map(|mut r| {
                r.latex = format!(r"-\left({}\right)", r.latex);
                r.plain = format!("-({})", r.plain);
                if let Some(nv) = r.numeric_value.take() {
                    if let Ok(v) = nv.parse::<f64>() {
                        r.numeric_value = Some(format_clean_float(-v));
                    }
                }
                r
            })
        }),
        _ => None,
    }
}

fn is_matrix_expr(e: &Expr) -> bool {
    matches!(e, Expr::Matrix(_))
}

fn is_vector_expr(e: &Expr) -> bool {
    matches!(e, Expr::Vector(_))
}

fn eval_matrix_nums(expr: &Expr, angle_mode: AngleMode) -> Result<Vec<Vec<f64>>, String> {
    let Expr::Matrix(rows) = expr else {
        return Err("Esperada uma matriz".to_string());
    };
    if rows.is_empty() || rows[0].is_empty() {
        return Err("Matriz vazia".to_string());
    }
    let cols = rows[0].len();
    let vars = HashMap::new();
    let mut out = Vec::with_capacity(rows.len());
    for row in rows {
        if row.len() != cols {
            return Err("Linhas da matriz possuem tamanhos diferentes".to_string());
        }
        let mut r = Vec::with_capacity(cols);
        for c in row {
            r.push(eval_expr(c, &vars, angle_mode)?);
        }
        out.push(r);
    }
    Ok(out)
}

fn eval_vector_nums(expr: &Expr, angle_mode: AngleMode) -> Result<Vec<f64>, String> {
    let vars = HashMap::new();
    match expr {
        Expr::Vector(items) => items
            .iter()
            .map(|c| eval_expr(c, &vars, angle_mode))
            .collect(),
        Expr::Matrix(rows) if rows.len() == 1 => rows[0]
            .iter()
            .map(|c| eval_expr(c, &vars, angle_mode))
            .collect(),
        _ => Err("Esperado um vetor".to_string()),
    }
}

fn matrix_to_expr(m: &[Vec<f64>]) -> Expr {
    Expr::Matrix(
        m.iter()
            .map(|r| r.iter().map(|&v| Expr::num(v)).collect())
            .collect(),
    )
}

fn eval_matrix_binary(
    a: &Expr,
    b: &Expr,
    op: char,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let ma = eval_matrix_nums(a, angle_mode)?;
    let mb = eval_matrix_nums(b, angle_mode)?;
    let ra = ma.len();
    let ca = ma[0].len();
    let rb = mb.len();
    let cb = mb[0].len();

    let res = match op {
        '+' | '-' => {
            if ra != rb || ca != cb {
                return Err("Dimensoes de matrizes incompativeis".to_string());
            }
            let sign = if op == '+' { 1.0 } else { -1.0 };
            (0..ra)
                .map(|i| (0..ca).map(|j| ma[i][j] + sign * mb[i][j]).collect())
                .collect::<Vec<Vec<f64>>>()
        }
        '*' => {
            if ca != rb {
                return Err("Colunas de A devem igualar linhas de B".to_string());
            }
            let mut out = vec![vec![0.0; cb]; ra];
            for i in 0..ra {
                for j in 0..cb {
                    let mut sum = 0.0;
                    for k in 0..ca {
                        sum += ma[i][k] * mb[k][j];
                    }
                    out[i][j] = sum;
                }
            }
            out
        }
        _ => unreachable!(),
    };

    let expr_res = matrix_to_expr(&res);
    steps.push(
        "Operacao matricial",
        expr_res.to_latex(),
        format!("Operacao ({op}) entre matrizes"),
    );
    Ok(CasLinalgResult {
        latex: expr_res.to_latex(),
        plain: expr_res.to_plain(),
        numeric_value: None,
    })
}

fn eval_matrix_scalar(
    mat_expr: &Expr,
    scalar_expr: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let m = eval_matrix_nums(mat_expr, angle_mode)?;
    let k = eval_expr(scalar_expr, &HashMap::new(), angle_mode)?;
    let scaled: Vec<Vec<f64>> = m
        .into_iter()
        .map(|row| row.into_iter().map(|v| v * k).collect())
        .collect();
    let res = matrix_to_expr(&scaled);
    steps.push(
        "Multiplicacao por escalar",
        res.to_latex(),
        format!("Multiplicando matriz por {}", format_clean_float(k)),
    );
    Ok(CasLinalgResult {
        latex: res.to_latex(),
        plain: res.to_plain(),
        numeric_value: None,
    })
}

fn mat_mul_raw(ma: &[Vec<f64>], mb: &[Vec<f64>]) -> Vec<Vec<f64>> {
    let ra = ma.len();
    let ca = ma[0].len();
    let cb = mb[0].len();
    let mut out = vec![vec![0.0; cb]; ra];
    for i in 0..ra {
        for j in 0..cb {
            let mut sum = 0.0;
            for k in 0..ca {
                sum += ma[i][k] * mb[k][j];
            }
            out[i][j] = sum;
        }
    }
    out
}

fn eval_matrix_power(
    mat_expr: &Expr,
    exp_expr: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let exp = eval_expr(exp_expr, &HashMap::new(), angle_mode)?;
    if (exp + 1.0).abs() < 1e-10 {
        return eval_inv(mat_expr, angle_mode, steps);
    }
    let k = exp.round() as i32;
    if k < 0 || (exp - k as f64).abs() > 1e-9 || k > 20 {
        return Err("Expoente matricial deve ser -1 ou inteiro 0..20".to_string());
    }
    let m = eval_matrix_nums(mat_expr, angle_mode)?;
    let n = m.len();
    if n != m[0].len() {
        return Err("Potencia matricial requer matriz quadrada".to_string());
    }
    let mut acc = vec![vec![0.0; n]; n];
    for i in 0..n {
        acc[i][i] = 1.0;
    }
    for _ in 0..k {
        acc = mat_mul_raw(&acc, &m);
    }
    let res = matrix_to_expr(&acc);
    steps.push(
        format!("Potencia matricial (M^{k})"),
        res.to_latex(),
        "Multiplicacao matricial iterada",
    );
    Ok(CasLinalgResult {
        latex: res.to_latex(),
        plain: res.to_plain(),
        numeric_value: None,
    })
}

fn eval_vector_binary(
    a: &Expr,
    b: &Expr,
    op: char,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let va = eval_vector_nums(a, angle_mode)?;
    let vb = eval_vector_nums(b, angle_mode)?;
    if va.len() != vb.len() {
        return Err("Vetores devem ter mesma dimensao".to_string());
    }
    let sign = if op == '+' { 1.0 } else { -1.0 };
    let v: Vec<Expr> = va
        .into_iter()
        .zip(vb)
        .map(|(x, y)| Expr::num(x + sign * y))
        .collect();
    let res = Expr::Vector(v);
    steps.push(
        "Operacao vetorial",
        res.to_latex(),
        "Operacao componente a componente",
    );
    Ok(CasLinalgResult {
        latex: res.to_latex(),
        plain: res.to_plain(),
        numeric_value: None,
    })
}

fn eval_vector_scalar(
    vec_expr: &Expr,
    scalar_expr: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let va = eval_vector_nums(vec_expr, angle_mode)?;
    let k = eval_expr(scalar_expr, &HashMap::new(), angle_mode)?;
    let res = Expr::Vector(va.into_iter().map(|x| Expr::num(x * k)).collect());
    steps.push(
        "Escalar x vetor",
        res.to_latex(),
        format!("Multiplicando vetor por {}", format_clean_float(k)),
    );
    Ok(CasLinalgResult {
        latex: res.to_latex(),
        plain: res.to_plain(),
        numeric_value: None,
    })
}

fn eval_vector_angle(
    a: &Expr,
    b: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let va = eval_vector_nums(a, angle_mode)?;
    let vb = eval_vector_nums(b, angle_mode)?;
    if va.len() != vb.len() {
        return Err("Vetores devem ter mesma dimensao".to_string());
    }
    let na = va.iter().map(|x| x * x).sum::<f64>().sqrt();
    let nb = vb.iter().map(|x| x * x).sum::<f64>().sqrt();
    if na < 1e-12 || nb < 1e-12 {
        return Err("Angulo indefinido para vetor nulo".to_string());
    }
    let dot: f64 = va.iter().zip(vb.iter()).map(|(x, y)| x * y).sum();
    let cos_theta = (dot / (na * nb)).clamp(-1.0, 1.0);
    let rad = cos_theta.acos();
    let val = if angle_mode == AngleMode::Deg {
        rad * 180.0 / PI
    } else {
        rad
    };
    let s = format_clean_float(val);
    let unit = if angle_mode == AngleMode::Deg { "°" } else { " rad" };
    steps.push(
        "Angulo entre vetores",
        format!(r"\theta = {s}"),
        r"Aplicando cos(\theta) = (u \cdot v) / (||u|| ||v||)",
    );
    Ok(CasLinalgResult {
        latex: format!("{s}{}", if angle_mode == AngleMode::Deg { r"^\circ" } else { "" }),
        plain: format!("{s}{unit}"),
        numeric_value: Some(s),
    })
}

fn eval_det(arg: &Expr, angle_mode: AngleMode, steps: &mut StepRecorder) -> Result<CasLinalgResult, String> {
    if let Ok(m) = eval_matrix_nums(arg, angle_mode) {
        let n = m.len();
        if n != m[0].len() {
            return Err("Determinante requer matriz quadrada".to_string());
        }
        let det = determinant(&m);
        let s = format_clean_float(det);
        if n == 2 {
            steps.push(
                "Determinante 2x2",
                format!(
                    r"\det(M) = ({})({}) - ({})({}) = {s}",
                    format_clean_float(m[0][0]),
                    format_clean_float(m[1][1]),
                    format_clean_float(m[0][1]),
                    format_clean_float(m[1][0]),
                ),
                "Produto da diagonal principal menos diagonal secundaria",
            );
        } else if n == 3 {
            let c0 = m[1][1] * m[2][2] - m[1][2] * m[2][1];
            let c1 = m[1][0] * m[2][2] - m[1][2] * m[2][0];
            let c2 = m[1][0] * m[2][1] - m[1][1] * m[2][0];
            steps.push(
                "Expansao por Cofatores (3x3)",
                format!(
                    r"\det(M) = ({})({}) - ({})({}) + ({})({}) = {s}",
                    format_clean_float(m[0][0]),
                    format_clean_float(c0),
                    format_clean_float(m[0][1]),
                    format_clean_float(c1),
                    format_clean_float(m[0][2]),
                    format_clean_float(c2),
                ),
                "Expansao de Laplace pela primeira linha",
            );
        } else {
            steps.push(
                format!("Determinante ({n}x{n})"),
                format!(r"\det(M) = {s}"),
                "Calculo por eliminacao gaussiana com pivoteamento parcial",
            );
        }
        return Ok(CasLinalgResult {
            latex: format!(r"\det = {s}"),
            plain: format!("det = {s}"),
            numeric_value: Some(s),
        });
    }

    // Symbolic 2x2 / 3x3 determinant fallback
    if let Expr::Matrix(rows) = arg {
        let n = rows.len();
        if n == 0 || rows.iter().any(|r| r.len() != n) {
            return Err("Determinante requer matriz quadrada".to_string());
        }
        let sym_det = if n == 2 {
            Expr::sub(
                Expr::mul(rows[0][0].clone(), rows[1][1].clone()),
                Expr::mul(rows[0][1].clone(), rows[1][0].clone()),
            )
        } else if n == 3 {
            let c0 = Expr::sub(
                Expr::mul(rows[1][1].clone(), rows[2][2].clone()),
                Expr::mul(rows[1][2].clone(), rows[2][1].clone()),
            );
            let c1 = Expr::sub(
                Expr::mul(rows[1][0].clone(), rows[2][2].clone()),
                Expr::mul(rows[1][2].clone(), rows[2][0].clone()),
            );
            let c2 = Expr::sub(
                Expr::mul(rows[1][0].clone(), rows[2][1].clone()),
                Expr::mul(rows[1][1].clone(), rows[2][0].clone()),
            );
            Expr::add(
                Expr::sub(
                    Expr::mul(rows[0][0].clone(), c0),
                    Expr::mul(rows[0][1].clone(), c1),
                ),
                Expr::mul(rows[0][2].clone(), c2),
            )
        } else {
            return Err("Determinante simbolico suportado apenas para matrizes 2x2 e 3x3".to_string());
        };
        let simplified = crate::cas::algebra::simplify(&sym_det, angle_mode, steps);
        steps.push(
            format!("Determinante simbolico ({n}x{n})"),
            simplified.to_latex(),
            "Expansao simbolica por cofatores",
        );
        return Ok(CasLinalgResult {
            latex: simplified.to_latex(),
            plain: simplified.to_plain(),
            numeric_value: None,
        });
    }

    Err("Determinante requer matriz valida".to_string())
}

fn determinant(m: &[Vec<f64>]) -> f64 {
    let n = m.len();
    if n == 1 {
        return m[0][0];
    }
    if n == 2 {
        return m[0][0] * m[1][1] - m[0][1] * m[1][0];
    }
    let mut a = m.to_vec();
    let mut det = 1.0;
    for i in 0..n {
        let mut pivot = i;
        for r in (i + 1)..n {
            if a[r][i].abs() > a[pivot][i].abs() {
                pivot = r;
            }
        }
        if a[pivot][i].abs() < 1e-12 {
            return 0.0;
        }
        if pivot != i {
            a.swap(i, pivot);
            det = -det;
        }
        det *= a[i][i];
        let diag = a[i][i];
        for r in (i + 1)..n {
            let factor = a[r][i] / diag;
            for c in i..n {
                a[r][c] -= factor * a[i][c];
            }
        }
    }
    det
}

fn eval_inv(arg: &Expr, angle_mode: AngleMode, steps: &mut StepRecorder) -> Result<CasLinalgResult, String> {
    let m = eval_matrix_nums(arg, angle_mode)?;
    let n = m.len();
    if n != m[0].len() {
        return Err("Inversa requer matriz quadrada".to_string());
    }
    let mut aug = vec![vec![0.0; 2 * n]; n];
    for i in 0..n {
        for j in 0..n {
            aug[i][j] = m[i][j];
        }
        aug[i][n + i] = 1.0;
    }
    for i in 0..n {
        let mut pivot = i;
        for r in (i + 1)..n {
            if aug[r][i].abs() > aug[pivot][i].abs() {
                pivot = r;
            }
        }
        if aug[pivot][i].abs() < 1e-12 {
            return Err("Matriz singular: determinante nulo, nao invertivel".to_string());
        }
        aug.swap(i, pivot);
        let div = aug[i][i];
        for c in 0..(2 * n) {
            aug[i][c] /= div;
        }
        for r in 0..n {
            if r == i {
                continue;
            }
            let factor = aug[r][i];
            for c in 0..(2 * n) {
                aug[r][c] -= factor * aug[i][c];
            }
        }
    }
    let inv: Vec<Vec<f64>> = aug.into_iter().map(|r| r[n..].to_vec()).collect();
    let expr_inv = matrix_to_expr(&inv);
    steps.push(
        "Matriz inversa (Gauss-Jordan)",
        format!("M^{{-1}} = {}", expr_inv.to_latex()),
        "Escalonamento com matriz identidade aumentada",
    );
    Ok(CasLinalgResult {
        latex: expr_inv.to_latex(),
        plain: expr_inv.to_plain(),
        numeric_value: None,
    })
}

fn eval_transpose(
    arg: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let m = eval_matrix_nums(arg, angle_mode)?;
    let r = m.len();
    let c = m[0].len();
    let mut t = vec![vec![0.0; r]; c];
    for i in 0..r {
        for j in 0..c {
            t[j][i] = m[i][j];
        }
    }
    let expr_t = matrix_to_expr(&t);
    steps.push("Transposta", format!("M^T = {}", expr_t.to_latex()), "Troca de linhas por colunas");
    Ok(CasLinalgResult {
        latex: expr_t.to_latex(),
        plain: expr_t.to_plain(),
        numeric_value: None,
    })
}

fn eval_trace(
    arg: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let m = eval_matrix_nums(arg, angle_mode)?;
    if m.len() != m[0].len() {
        return Err("Traco requer matriz quadrada".to_string());
    }
    let tr: f64 = (0..m.len()).map(|i| m[i][i]).sum();
    let s = format_clean_float(tr);
    steps.push("Traco da matriz", format!(r"\operatorname{{tr}}(M) = {s}"), "Soma da diagonal principal");
    Ok(CasLinalgResult {
        latex: format!(r"\operatorname{{tr}} = {s}"),
        plain: format!("trace = {s}"),
        numeric_value: Some(s),
    })
}

fn compute_rref(m: &[Vec<f64>]) -> (Vec<Vec<f64>>, usize) {
    let rows = m.len();
    let cols = m[0].len();
    let mut a = m.to_vec();
    let mut r = 0usize;
    let mut rank = 0usize;
    for c in 0..cols {
        if r >= rows {
            break;
        }
        let mut pivot = r;
        for i in (r + 1)..rows {
            if a[i][c].abs() > a[pivot][c].abs() {
                pivot = i;
            }
        }
        if a[pivot][c].abs() < 1e-11 {
            continue;
        }
        a.swap(r, pivot);
        let div = a[r][c];
        for j in c..cols {
            a[r][j] /= div;
        }
        for i in 0..rows {
            if i == r {
                continue;
            }
            let factor = a[i][c];
            if factor.abs() > 1e-12 {
                for j in c..cols {
                    a[i][j] -= factor * a[r][j];
                }
            }
        }
        r += 1;
        rank += 1;
    }
    (a, rank)
}

fn eval_rref(arg: &Expr, angle_mode: AngleMode, steps: &mut StepRecorder) -> Result<CasLinalgResult, String> {
    let m = eval_matrix_nums(arg, angle_mode)?;
    let (rref, _) = compute_rref(&m);
    let expr = matrix_to_expr(&rref);
    steps.push(
        "Forma escalonada reduzida (RREF)",
        expr.to_latex(),
        "Eliminacao de Gauss-Jordan completa",
    );
    Ok(CasLinalgResult {
        latex: expr.to_latex(),
        plain: expr.to_plain(),
        numeric_value: None,
    })
}

fn eval_rank(arg: &Expr, angle_mode: AngleMode, steps: &mut StepRecorder) -> Result<CasLinalgResult, String> {
    let m = eval_matrix_nums(arg, angle_mode)?;
    let (_, rank) = compute_rref(&m);
    let s = rank.to_string();
    steps.push(
        "Posto (Rank) da matriz",
        format!(r"\operatorname{{rank}}(M) = {s}"),
        "Numero de pivos nao nulos na forma escalonada",
    );
    Ok(CasLinalgResult {
        latex: format!(r"\operatorname{{rank}} = {s}"),
        plain: format!("rank = {s}"),
        numeric_value: Some(s),
    })
}

fn eval_eigenvalues(
    arg: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let m = eval_matrix_nums(arg, angle_mode)?;
    let n = m.len();
    if n != m[0].len() {
        return Err("Autovalores requerem matriz quadrada".to_string());
    }
    if n == 2 {
        let tr = m[0][0] + m[1][1];
        let det = m[0][0] * m[1][1] - m[0][1] * m[1][0];
        let disc = tr * tr - 4.0 * det;
        let latex = if disc >= -1e-10 {
            let sd = disc.max(0.0).sqrt();
            let l1 = format_clean_float(0.5 * (tr - sd));
            let l2 = format_clean_float(0.5 * (tr + sd));
            format!(r"\lambda_1 = {l1}, \quad \lambda_2 = {l2}")
        } else {
            let r = format_clean_float(0.5 * tr);
            let im = format_clean_float(0.5 * (-disc).sqrt());
            format!(r"\lambda = {r} \pm {im}i")
        };
        steps.push(
            "Polinomio caracteristico",
            latex.clone(),
            format!(r"\lambda^2 - ({})\lambda + ({}) = 0", format_clean_float(tr), format_clean_float(det)),
        );
        return Ok(CasLinalgResult {
            latex: latex.clone(),
            plain: latex,
            numeric_value: None,
        });
    }
    if n == 3 {
        // det(lambda I - A) = lambda^3 - tr*lambda^2 + s2*lambda - det = 0
        let tr = m[0][0] + m[1][1] + m[2][2];
        let m00 = m[1][1] * m[2][2] - m[1][2] * m[2][1];
        let m11 = m[0][0] * m[2][2] - m[0][2] * m[2][0];
        let m22 = m[0][0] * m[1][1] - m[0][1] * m[1][0];
        let s2 = m00 + m11 + m22;
        let det = determinant(&m);
        let poly = [-det, s2, -tr, 1.0];
        let roots = poly_roots_complex(&poly);
        let parts_latex: Vec<String> = roots
            .iter()
            .enumerate()
            .map(|(i, &r)| format!(r"\lambda_{{{}}} = {}", i + 1, format_complex_string(r)))
            .collect();
        let parts_plain: Vec<String> = roots
            .iter()
            .enumerate()
            .map(|(i, &r)| format!("lambda_{} = {}", i + 1, format_complex_string(r)))
            .collect();
        let latex = parts_latex.join(r", \quad ");
        let plain = parts_plain.join(", ");
        steps.push(
            "Polinomio caracteristico 3x3",
            latex.clone(),
            "Raizes de lambda^3 - tr(A)lambda^2 + s2*lambda - det(A) = 0",
        );
        return Ok(CasLinalgResult {
            latex,
            plain,
            numeric_value: None,
        });
    }
    Err("Autovalores suportados para matrizes 2x2 e 3x3".to_string())
}

fn eval_dot(
    a: &Expr,
    b: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let va = eval_vector_nums(a, angle_mode)?;
    let vb = eval_vector_nums(b, angle_mode)?;
    if va.len() != vb.len() {
        return Err("Vetores devem ter mesma dimensao".to_string());
    }
    let d: f64 = va.iter().zip(vb.iter()).map(|(x, y)| x * y).sum();
    let s = format_clean_float(d);
    steps.push("Produto escalar", format!(r"\vec{{u}} \cdot \vec{{v}} = {s}"), "Soma dos produtos componente a componente");
    Ok(CasLinalgResult {
        latex: s.clone(),
        plain: s.clone(),
        numeric_value: Some(s),
    })
}

fn eval_cross(
    a: &Expr,
    b: &Expr,
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let va = eval_vector_nums(a, angle_mode)?;
    let vb = eval_vector_nums(b, angle_mode)?;
    if va.len() != 3 || vb.len() != 3 {
        return Err("Produto vetorial requer vetores 3D".to_string());
    }
    let res = vec![
        va[1] * vb[2] - va[2] * vb[1],
        va[2] * vb[0] - va[0] * vb[2],
        va[0] * vb[1] - va[1] * vb[0],
    ];
    let vexpr = Expr::Vector(res.into_iter().map(Expr::num).collect());
    steps.push("Produto vetorial", vexpr.to_latex(), "Determinante simbolico i, j, k");
    Ok(CasLinalgResult {
        latex: vexpr.to_latex(),
        plain: vexpr.to_plain(),
        numeric_value: None,
    })
}

fn eval_norm(arg: &Expr, angle_mode: AngleMode, steps: &mut StepRecorder) -> Result<CasLinalgResult, String> {
    let v = eval_vector_nums(arg, angle_mode)?;
    let n = v.iter().map(|x| x * x).sum::<f64>().sqrt();
    let s = format_clean_float(n);
    steps.push("Norma Euclidiana", format!(r"\|\vec{{v}}\| = {s}"), "Raiz da soma dos quadrados");
    Ok(CasLinalgResult {
        latex: s.clone(),
        plain: s.clone(),
        numeric_value: Some(s),
    })
}

/// Solves a system of linear equations using Gaussian elimination with partial pivoting.
pub fn solve_linear_system(
    eqs: &[Expr],
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    if eqs.is_empty() {
        return Err("Sistema vazio".to_string());
    }
    let mut vars_set = BTreeSet::new();
    let mut normalized = Vec::with_capacity(eqs.len());
    for eq in eqs {
        let diff = match eq {
            Expr::Equation(l, r) => simplify_quiet(&Expr::sub((**l).clone(), (**r).clone()), angle_mode),
            other => simplify_quiet(other, angle_mode),
        };
        for v in diff.free_vars() {
            vars_set.insert(v);
        }
        normalized.push(diff);
    }

    let vars: Vec<String> = vars_set.into_iter().collect();
    if vars.is_empty() {
        return Err("Nenhuma variavel encontrada no sistema".to_string());
    }
    if normalized.len() < vars.len() {
        return Err(format!(
            "Sistema subdeterminado: {} equacoes para {} variaveis",
            normalized.len(),
            vars.len()
        ));
    }

    let n = vars.len();
    let m = normalized.len();
    let mut aug = vec![vec![0.0; n + 1]; m];

    for (row_idx, expr) in normalized.iter().enumerate() {
        let Ok((const_val, coeffs)) = extract_linear_coeffs(expr, &vars, angle_mode) else {
            return solve_nonlinear_system(&normalized, &vars, angle_mode, steps);
        };
        for (col_idx, c) in coeffs.into_iter().enumerate() {
            aug[row_idx][col_idx] = c;
        }
        aug[row_idx][n] = -const_val;
    }

    // Gaussian elimination with partial pivoting
    for i in 0..n {
        let mut pivot = i;
        for r in (i + 1)..m {
            if aug[r][i].abs() > aug[pivot][i].abs() {
                pivot = r;
            }
        }
        if aug[pivot][i].abs() < 1e-11 {
            return Err("Sistema singular ou com infinitas solucoes".to_string());
        }
        aug.swap(i, pivot);
        let div = aug[i][i];
        for c in i..=n {
            aug[i][c] /= div;
        }
        for r in 0..m {
            if r == i {
                continue;
            }
            let factor = aug[r][i];
            for c in i..=n {
                aug[r][c] -= factor * aug[i][c];
            }
        }
    }

    // Verify any extra rows are consistent
    for row in aug.iter().skip(n) {
        if row[n].abs() > 1e-6 {
            return Err("Sistema linear inconsistente (sem solucao)".to_string());
        }
    }

    let pairs_latex: Vec<String> = vars
        .iter()
        .enumerate()
        .map(|(i, v)| format!("{v} = {}", format_clean_float(aug[i][n])))
        .collect();
    let latex = pairs_latex.join(r", \quad ");
    let plain = pairs_latex.join(", ");

    steps.push(
        "Eliminacao Gaussiana",
        latex.clone(),
        "Escalonamento da matriz aumentada do sistema linear",
    );

    Ok(CasLinalgResult {
        latex,
        plain: plain.clone(),
        numeric_value: Some(plain),
    })
}

fn extract_linear_coeffs(
    expr: &Expr,
    vars: &[String],
    angle_mode: AngleMode,
) -> Result<(f64, Vec<f64>), String> {
    let mut zero_map = HashMap::new();
    for v in vars {
        zero_map.insert(v.clone(), 0.0);
    }
    let c0 = eval_expr(expr, &zero_map, angle_mode)?;
    let mut coeffs = Vec::with_capacity(vars.len());
    for v in vars {
        let mut probe = zero_map.clone();
        probe.insert(v.clone(), 1.0);
        let val1 = eval_expr(expr, &probe, angle_mode)?;
        probe.insert(v.clone(), 2.0);
        let val2 = eval_expr(expr, &probe, angle_mode)?;
        let c1 = val1 - c0;
        let c2 = val2 - val1;
        if (c1 - c2).abs() > 1e-6 {
            return Err("Sistema contem termos nao lineares".to_string());
        }
        coeffs.push(c1);
    }
    Ok((c0, coeffs))
}

fn solve_nonlinear_system(
    eqs: &[Expr],
    vars: &[String],
    angle_mode: AngleMode,
    steps: &mut StepRecorder,
) -> Result<CasLinalgResult, String> {
    let n = vars.len();
    if eqs.len() != n {
        return Err("Sistema nao linear requer numero igual de equacoes e variaveis".to_string());
    }
    let seeds: &[&[f64]] = if n == 2 {
        &[
            &[1.0, 2.0],
            &[2.0, 1.0],
            &[3.0, 4.0],
            &[-1.0, 2.0],
            &[0.5, -0.5],
            &[-2.0, -3.0],
        ]
    } else {
        &[&[1.0; 8], &[-1.0, 1.0, 2.0, 0.5, -0.5, 1.0, 1.0, 1.0]]
    };

    for seed in seeds {
        let mut x: Vec<f64> = (0..n).map(|i| seed[i % seed.len()]).collect();
        if run_newton_system(eqs, vars, &mut x, angle_mode) {
            let pairs: Vec<String> = vars
                .iter()
                .enumerate()
                .map(|(i, v)| format!("{v} = {}", format_clean_float(x[i])))
                .collect();
            let latex = pairs.join(r", \quad ");
            let plain = pairs.join(", ");
            steps.push(
                "Metodo de Newton-Raphson multivariavel",
                latex.clone(),
                "Resolucao iterativa do sistema nao linear via Jacobiano numerico",
            );
            return Ok(CasLinalgResult {
                latex,
                plain: plain.clone(),
                numeric_value: Some(plain),
            });
        }
    }
    Err("Nao foi possivel convergir para solucao do sistema nao linear".to_string())
}

fn run_newton_system(
    eqs: &[Expr],
    vars: &[String],
    x: &mut [f64],
    angle_mode: AngleMode,
) -> bool {
    let n = vars.len();
    let h = 1e-6_f64;
    let eval_vec = |pt: &[f64]| -> Option<Vec<f64>> {
        let mut map = HashMap::with_capacity(n);
        for (i, v) in vars.iter().enumerate() {
            map.insert(v.clone(), pt[i]);
        }
        eqs.iter()
            .map(|e| eval_expr(e, &map, angle_mode).ok().filter(|v| v.is_finite()))
            .collect()
    };

    for _ in 0..60 {
        let Some(f0) = eval_vec(x) else {
            return false;
        };
        let norm_sq: f64 = f0.iter().map(|v| v * v).sum();
        if norm_sq < 1e-16 {
            return true;
        }
        let mut aug = vec![vec![0.0; n + 1]; n];
        for j in 0..n {
            let mut xp = x.to_vec();
            let mut xm = x.to_vec();
            xp[j] += h;
            xm[j] -= h;
            let (Some(fp), Some(fm)) = (eval_vec(&xp), eval_vec(&xm)) else {
                return false;
            };
            for i in 0..n {
                aug[i][j] = (fp[i] - fm[i]) / (2.0 * h);
            }
        }
        for i in 0..n {
            aug[i][n] = -f0[i];
        }
        if !gaussian_solve_inplace(&mut aug) {
            return false;
        }
        let mut step_sq = 0.0;
        for i in 0..n {
            let d = aug[i][n];
            x[i] += d;
            step_sq += d * d;
        }
        if step_sq < 1e-20 {
            return eval_vec(x).is_some_and(|fv| fv.iter().map(|v| v * v).sum::<f64>() < 1e-12);
        }
    }
    eval_vec(x).is_some_and(|fv| fv.iter().map(|v| v * v).sum::<f64>() < 1e-10)
}

fn gaussian_solve_inplace(aug: &mut [Vec<f64>]) -> bool {
    let n = aug.len();
    for i in 0..n {
        let mut pivot = i;
        for r in (i + 1)..n {
            if aug[r][i].abs() > aug[pivot][i].abs() {
                pivot = r;
            }
        }
        if aug[pivot][i].abs() < 1e-12 {
            return false;
        }
        aug.swap(i, pivot);
        let div = aug[i][i];
        for c in i..=n {
            aug[i][c] /= div;
        }
        for r in 0..n {
            if r == i {
                continue;
            }
            let factor = aug[r][i];
            for c in i..=n {
                aug[r][c] -= factor * aug[i][c];
            }
        }
    }
    true
}
