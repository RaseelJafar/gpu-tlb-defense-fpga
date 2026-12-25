"""Bit-exact model of the Phase 5 FPGA detector datapath (with the fault switches)."""
import math
AMP, Q, RS, NMAX, NMIN = 17, 24, 8, 128, 8
DARK = [26, 43, 66, 95, 234, 243, 244, 247]
TW = {N: [(int(round((1 << AMP)*math.cos(2*math.pi*m/N))), int(round((1 << AMP)*math.sin(2*math.pi*m/N))))
          for m in range(N)] for N in range(NMIN, NMAX+1)}
def tw_base(N): return N*(N-1)//2 - NMIN*(NMIN-1)//2
def bank_round(v, d):
    q, r = divmod(v, d)
    if 2*r < d: return q
    if 2*r > d: return q+1
    return q if q % 2 == 0 else q+1
def rows_SD(T, cls, steer):
    """Row reduction done on chip: S = sum of capped fills, D = dark-set sum (steering zeroes dark sets)."""
    S, D = [], []
    for row in T:
        r = [min(int(v), 8) for v in row]
        d = sum(r[s] for s in DARK)
        s = sum(r)
        if steer and cls == "benign": s, d = s - d, 0
        S.append(s); D.append(d)
    return S, D
def C_q(S, period=20, nomean=False):
    N = len(S)
    if N < NMIN: return 0, 0
    s1 = sum(S); s2 = sum(x*x for x in S); a = sum(x if n % 2 == 0 else -x for n, x in enumerate(S))
    tot2 = N*s2 - s1*s1
    if tot2 == 0: return 0, 0
    if N % 2 == 0: tot2 += a*a
    e = 0; nb = 0
    for h in (1, 2, 3):
        c = bank_round(N*h, period)
        for b in (c-1, c, c+1):
            if 1 <= b <= N//2:
                nb += 1; re = im = 0; m = 0
                for x0 in S:
                    x = N*x0 - (0 if nomean else s1)
                    cc, ss = TW[N][m]; re += x*cc; im += x*ss
                    m += b
                    if m >= N: m -= N
                re = (re + (1 << (RS-1))) >> RS; im = (im + (1 << (RS-1))) >> RS
                e += re*re + im*im
    den = (tot2*N*N) << (2*(AMP-RS))
    if 2*e >= den: return 1 << Q, nb
    return (2*e << Q) // den, nb
def H_q(D, hpoff=False): return 0 if hpoff else (sum(D) << (Q-6)) // len(D)
def score(A, Bq, Cq, Hq): return 15*(1 << Q)*A + 20*Bq + 35*Cq + 30*Hq
