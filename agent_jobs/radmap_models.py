"""Learned models and feature builders for the radmap study (TH-1 section 3)."""
import math
import numpy as np

try:
    import torch
    import torch.nn as nn
    import torch.nn.functional as F
    HAS_TORCH = True
except Exception:
    HAS_TORCH = False


# ------------------------------------------------------------------ 3D U-Net
if HAS_TORCH:
    class ConvBlock3D(nn.Module):
        def __init__(self, cin, cout):
            super().__init__()
            self.c1 = nn.Conv3d(cin, cout, 3, padding=1)
            self.g1 = nn.GroupNorm(8, cout)
            self.c2 = nn.Conv3d(cout, cout, 3, padding=1)
            self.g2 = nn.GroupNorm(8, cout)

        def forward(self, x):
            x = F.gelu(self.g1(self.c1(x)))
            x = F.gelu(self.g2(self.c2(x)))
            return x

    class UNet3D(nn.Module):
        def __init__(self, cin=26):
            super().__init__()
            self.e1 = ConvBlock3D(cin, 32)
            self.e2 = ConvBlock3D(32, 64)
            self.e3 = ConvBlock3D(64, 128)
            self.e4 = ConvBlock3D(128, 256)
            self.b = ConvBlock3D(256, 256)
            self.d4 = ConvBlock3D(256 + 256, 128)
            self.d3 = ConvBlock3D(128 + 128, 64)
            self.d2 = ConvBlock3D(64 + 64, 32)
            self.d1 = ConvBlock3D(32 + 32, 32)
            self.out = nn.Conv3d(32, 1, 1)

        def forward(self, x):
            e1 = self.e1(x)
            e2 = self.e2(F.max_pool3d(e1, 2))
            e3 = self.e3(F.max_pool3d(e2, 2))
            e4 = self.e4(F.max_pool3d(e3, 2))
            b = self.b(F.max_pool3d(e4, 2))
            u = F.interpolate(b, size=e4.shape[2:], mode="trilinear", align_corners=False)
            u = self.d4(torch.cat([u, e4], 1))
            u = F.interpolate(u, size=e3.shape[2:], mode="trilinear", align_corners=False)
            u = self.d3(torch.cat([u, e3], 1))
            u = F.interpolate(u, size=e2.shape[2:], mode="trilinear", align_corners=False)
            u = self.d2(torch.cat([u, e2], 1))
            u = F.interpolate(u, size=e1.shape[2:], mode="trilinear", align_corners=False)
            u = self.d1(torch.cat([u, e1], 1))
            return self.out(u)


# ------------------------------------------------------------------ coordinate MLP (NF / TL-PINN)
if HAS_TORCH:
    class MLPRes(nn.Module):
        """Coordinate MLP: 5 hidden layers width 256, SiLU, residual every 2 layers."""
        def __init__(self, din, width=256, n_hidden=5, n_res_blocks=2):
            super().__init__()
            self.lin_in = nn.Linear(din, width)
            self.hidden = nn.ModuleList([nn.Linear(width, width) for _ in range(n_hidden - 1)])
            self.lin_out = nn.Linear(width, 1)

        def forward(self, x):
            h = F.silu(self.lin_in(x))
            for i, l in enumerate(self.hidden):
                hn = F.silu(l(h))
                if i % 2 == 1:
                    hn = hn + h
                h = hn
            return self.lin_out(h)

    class MLPRes6(nn.Module):
        """6 hidden layers width 256, SiLU, residual every 2 layers (TL-PINN base)."""
        def __init__(self, din, width=256):
            super().__init__()
            self.lin_in = nn.Linear(din, width)
            self.lins = nn.ModuleList([nn.Linear(width, width) for _ in range(5)])
            self.lin_out = nn.Linear(width, 1)

        def forward(self, x):
            h = F.silu(self.lin_in(x))
            for i, l in enumerate(self.lins):
                hn = F.silu(l(h))
                if i % 2 == 1:
                    hn = hn + h
                h = hn
            return self.lin_out(h)


# ------------------------------------------------------------------ Fourier neural operator
if HAS_TORCH:
    class SpectralConv3d(nn.Module):
        def __init__(self, cin, cout, kx, ky, kz):
            super().__init__()
            self.cin, self.cout = cin, cout
            self.kx, self.ky, self.kz = kx, ky, kz
            scale = 1.0 / (cin * cout)
            # real-valued parameters (AMP GradScaler does not support complex grads)
            self.wr = nn.Parameter(scale * torch.randn(cin, cout, kx, ky, kz))
            self.wi = nn.Parameter(scale * torch.randn(cin, cout, kx, ky, kz))

        def forward(self, x):
            # x: [B, C, D(y), H(x), W(z)] ; spectral conv entirely in float32/complex64 (AMP disabled here)
            dt = x.dtype
            try:
                ac = torch.autocast(device_type=x.device.type, enabled=False)
            except Exception:
                from contextlib import nullcontext
                ac = nullcontext()
            with ac:
                x32 = x.float()
                x_ft = torch.fft.rfftn(x32, dim=(-3, -2, -1), norm="ortho")
                kx = min(self.kx, x_ft.shape[-3])
                ky = min(self.ky, x_ft.shape[-2])
                kz = min(self.kz, x_ft.shape[-1])
                wr = self.wr[:, :, :kx, :ky, :kz].float()
                wi = self.wi[:, :, :kx, :ky, :kz].float()
                xf = x_ft[:, :, :kx, :ky, :kz]
                out_ft = torch.zeros_like(x_ft)
                out_ft[:, :, :kx, :ky, :kz] = (torch.einsum("bixyz,ioxyz->boxyz", xf, wr)
                                                + 1j * torch.einsum("bixyz,ioxyz->boxyz", xf, wi))
                y = torch.fft.irfftn(out_ft, s=x.shape[-3:], dim=(-3, -2, -1), norm="ortho")
                if torch.is_complex(y):
                    y = y.real
            return y.to(dt)

    class FNOBlock(nn.Module):
        def __init__(self, width, modes):
            super().__init__()
            self.spec = SpectralConv3d(width, width, *modes)
            self.point = nn.Conv3d(width, width, 1)

        def forward(self, x):
            s = self.spec(x)
            if torch.is_complex(s):
                s = s.real
            return F.gelu(s + self.point(x))

    class PIFNO(nn.Module):
        def __init__(self, cin=26, width=32, modes=(12, 12, 8), n_layers=4):
            super().__init__()
            self.lift = nn.Conv3d(cin, width, 1)
            self.blocks = nn.ModuleList([FNOBlock(width, modes) for _ in range(n_layers)])
            self.proj = nn.Conv3d(width, 1, 1)

        def forward(self, x):
            h = self.lift(x)
            for b in self.blocks:
                h = b(h)
            return self.proj(h)


# ------------------------------------------------------------------ CNN-Transformer hybrid (2D per slice)
if HAS_TORCH:
    class ConvBlock2D(nn.Module):
        def __init__(self, cin, cout):
            super().__init__()
            self.c1 = nn.Conv2d(cin, cout, 3, padding=1)
            self.g1 = nn.GroupNorm(8, cout)
            self.c2 = nn.Conv2d(cout, cout, 3, padding=1)
            self.g2 = nn.GroupNorm(8, cout)

        def forward(self, x):
            x = F.gelu(self.g1(self.c1(x)))
            x = F.gelu(self.g2(self.c2(x)))
            return x

    class CNNT(nn.Module):
        def __init__(self, cin=26, d_model=128, nhead=4, nlayers=4):
            super().__init__()
            self.s1 = ConvBlock2D(cin, 32)
            self.down1 = nn.Conv2d(32, 64, 3, stride=2, padding=1)
            self.s2 = ConvBlock2D(64, 64)
            self.down2 = nn.Conv2d(64, 128, 3, stride=2, padding=1)
            self.s3 = ConvBlock2D(128, 128)
            self.down3 = nn.Conv2d(128, 128, 3, stride=2, padding=1)
            self.s4 = ConvBlock2D(128, 128)
            enc = nn.TransformerEncoderLayer(d_model=d_model, nhead=nhead, dim_feedforward=d_model * 4,
                                             dropout=0.0, activation="gelu", batch_first=True, norm_first=True)
            self.tr = nn.TransformerEncoder(enc, num_layers=nlayers)
            self.up3 = nn.ConvTranspose2d(128, 128, 2, stride=2)
            self.c3 = ConvBlock2D(128 + 128, 128)
            self.up2 = nn.ConvTranspose2d(128, 64, 2, stride=2)
            self.c2 = ConvBlock2D(64 + 64, 64)
            self.up1 = nn.ConvTranspose2d(64, 32, 2, stride=2)
            self.c1 = ConvBlock2D(32 + 32, 32)
            self.out = nn.Conv2d(32, 1, 1)
            self.d_model = d_model

        def _pos_enc(self, H, W, device, dtype):
            ys = torch.arange(H, device=device, dtype=torch.float32)[:, None].expand(H, W)
            xs = torch.arange(W, device=device, dtype=torch.float32)[None, :].expand(H, W)
            dim = self.d_model // 4
            freqs = torch.exp(torch.arange(dim, device=device, dtype=torch.float32) * (-math.log(10000.0) / max(dim - 1, 1)))
            py = torch.stack([torch.sin(ys[..., None] * freqs), torch.cos(ys[..., None] * freqs)], -1).reshape(H * W, -1)
            px = torch.stack([torch.sin(xs[..., None] * freqs), torch.cos(xs[..., None] * freqs)], -1).reshape(H * W, -1)
            pe = torch.cat([py, px], dim=1)
            if pe.shape[1] < self.d_model:
                pe = F.pad(pe, (0, self.d_model - pe.shape[1]))
            return pe[:, :self.d_model].to(dtype)

        def forward(self, x):
            B, C, H, W = x.shape
            e1 = self.s1(x)
            e2 = self.s2(self.down1(e1))
            e3 = self.s3(self.down2(e2))
            e4 = self.s4(self.down3(e3))
            h, w = e4.shape[2], e4.shape[3]
            tok = e4.flatten(2).transpose(1, 2) + self._pos_enc(h, w, x.device, e4.dtype)[None]
            tok = self.tr(tok)
            t = tok.transpose(1, 2).reshape(B, self.d_model, h, w)
            u = self.c3(torch.cat([self.up3(t), e3], 1))
            u = self.c2(torch.cat([self.up2(u), e2], 1))
            u = self.c1(torch.cat([self.up1(u), e1], 1))
            return self.out(u)


# ------------------------------------------------------------------ 2D per-layer U-Net baseline
if HAS_TORCH:
    class UNet2D(nn.Module):
        def __init__(self, cin=26):
            super().__init__()
            self.e1 = ConvBlock2D(cin, 32)
            self.e2 = ConvBlock2D(32, 64)
            self.e3 = ConvBlock2D(64, 128)
            self.e4 = ConvBlock2D(128, 256)
            self.b = ConvBlock2D(256, 256)
            self.d4 = ConvBlock2D(256 + 256, 128)
            self.d3 = ConvBlock2D(128 + 128, 64)
            self.d2 = ConvBlock2D(64 + 64, 32)
            self.d1 = ConvBlock2D(32 + 32, 32)
            self.out = nn.Conv2d(32, 1, 1)

        def forward(self, x):
            e1 = self.e1(x)
            e2 = self.e2(F.max_pool2d(e1, 2))
            e3 = self.e3(F.max_pool2d(e2, 2))
            e4 = self.e4(F.max_pool2d(e3, 2))
            b = self.b(F.max_pool2d(e4, 2))
            u = F.interpolate(b, size=e4.shape[2:], mode="bilinear", align_corners=False)
            u = self.d4(torch.cat([u, e4], 1))
            u = F.interpolate(u, size=e3.shape[2:], mode="bilinear", align_corners=False)
            u = self.d3(torch.cat([u, e3], 1))
            u = F.interpolate(u, size=e2.shape[2:], mode="bilinear", align_corners=False)
            u = self.d2(torch.cat([u, e2], 1))
            u = F.interpolate(u, size=e1.shape[2:], mode="bilinear", align_corners=False)
            u = self.d1(torch.cat([u, e1], 1))
            return self.out(u)


# ------------------------------------------------------------------ feature builders (numpy, CPU)
def _neighbour_stats(H, valid_yx=None):
    """3x3 and 5x5 mean/max of H around each (y,x)."""
    H = np.asarray(H, dtype=np.float32)
    ny, nx = H.shape
    out = np.zeros((4, ny, nx), dtype=np.float32)
    for k, r in enumerate((1, 2)):
        pad = np.pad(H, r, mode="edge")
        stack = []
        for dy in range(2 * r + 1):
            for dx in range(2 * r + 1):
                stack.append(pad[dy:dy + ny, dx:dx + nx])
        st = np.stack(stack, 0)
        out[2 * k] = st.mean(0)
        out[2 * k + 1] = st.max(0)
    return out


def build_features(X, H, xVec, yVec, zVec, valid_mask, kind="nf"):
    """Return features [n_valid, F] float32 and flat indices of valid voxels.

    X: [26,ny,nx,nz] float32; H: [ny,nx]; valid_mask: [ny,nx,nz] bool.
    kind='nf': 26 ch + xy PE l=0..5 + z PE l=0..3 + 3x3/5x5 mean/max(H)  (62)
    kind='tlpinn': 26 ch + xyz PE l=0..5                                (62)
    """
    ny, nx, nz = valid_mask.shape
    vidx = np.flatnonzero(valid_mask.ravel())
    iy, ix, iz = np.unravel_index(vidx, (ny, nx, nz))
    feats = []
    # 26 channels at valid voxels
    Xv = X.reshape(26, -1)[:, vidx].T.astype(np.float32)
    feats.append(Xv)
    xv = xVec[ix].astype(np.float32)
    yv = yVec[iy].astype(np.float32)
    zv = zVec[iz].astype(np.float32)
    if kind == "nf":
        xy = np.stack([xv / 1000.0, yv / 1000.0], axis=1)
        for l in range(6):
            f = (2.0 ** l) * math.pi
            feats.append(np.sin(xy * f))
            feats.append(np.cos(xy * f))
        zz = (zv / 100.0)[:, None]
        for l in range(4):
            f = (2.0 ** l) * math.pi
            feats.append(np.sin(zz * f))
            feats.append(np.cos(zz * f))
        sidx = iy * nx + ix
        stats = _neighbour_stats(H).reshape(4, -1)[:, sidx].T.astype(np.float32)
        feats.append(stats)
    else:
        xyz = np.stack([xv / 1000.0, yv / 1000.0, zv / 100.0], axis=1)
        for l in range(6):
            f = (2.0 ** l) * math.pi
            feats.append(np.sin(xyz * f))
            feats.append(np.cos(xyz * f))
    return np.concatenate(feats, axis=1).astype(np.float32), vidx


def physics_terms_from_features(feats, kind="nf"):
    """Extract serving 3D distance (m) and LoS flag from the 26-channel block."""
    # channels 0..25 are the first 26 columns in both kinds
    r_m = feats[:, 9] * 1000.0
    los = feats[:, 25] > 0.5
    return r_m.astype(np.float32), los
