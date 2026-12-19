#!/usr/bin/env node
/* solbank-bridge.mjs — đồng bộ dữ liệu blockchain SolBank vào cơ sở dữ liệu Nuddle+ (Supabase).

   Cách dùng (Node 18 trở lên):
     SOLBANK_RPC=http://127.0.0.1:8899 \
     SUPABASE_URL=https://cuivzzfegzezmctjkdfi.supabase.co \
     SUPABASE_SERVICE_ROLE_KEY=<service_role key> \
     node solbank-bridge.mjs

   - SOLBANK_RPC: địa chỉ JSON-RPC của một validator SolBank (mặc định http://127.0.0.1:8899).
   - SOLBANK_MANIFEST: đường dẫn tệp manifest (mặc định ./solbank-manifest.json).
   - SUPABASE_SERVICE_ROLE_KEY là khóa bí mật, CHỈ đặt ở máy chạy script. Không đưa vào trang web.
   - Script chỉ ĐỌC chuỗi SolBank rồi ghi vào 6 bảng nuddle_solbank_*; không gửi giao dịch nào.
   - Chạy lại script bất cứ lúc nào để cập nhật số liệu mới nhất từ chuỗi. */

import fs from "node:fs";
import path from "node:path";

const RPC_URL = process.env.SOLBANK_RPC || "http://127.0.0.1:8899";
const SUPABASE_URL = (process.env.SUPABASE_URL || "").replace(/\/+$/, "");
const SERVICE_KEY = process.env.SUPABASE_SERVICE_ROLE_KEY || "";
const MANIFEST_PATH = process.env.SOLBANK_MANIFEST || path.join(process.cwd(), "solbank-manifest.json");

if (!SUPABASE_URL || !SERVICE_KEY) {
  console.error("Thiếu SUPABASE_URL hoặc SUPABASE_SERVICE_ROLE_KEY.");
  process.exit(1);
}

let rpcId = 0;
async function rpc(method, params = []) {
  const res = await fetch(RPC_URL, {
    method: "POST",
    headers: { "content-type": "application/json" },
    body: JSON.stringify({ jsonrpc: "2.0", id: ++rpcId, method, params }),
    signal: AbortSignal.timeout(10000)
  });
  if (!res.ok) throw new Error(`${method}: HTTP ${res.status}`);
  const json = await res.json();
  if (json.error) throw new Error(`${method}: ${json.error.message}`);
  return json.result;
}

async function upsert(table, rows, onConflict) {
  if (!rows.length) return;
  const url = `${SUPABASE_URL}/rest/v1/${table}?on_conflict=${encodeURIComponent(onConflict)}`;
  const res = await fetch(url, {
    method: "POST",
    headers: {
      apikey: SERVICE_KEY,
      authorization: `Bearer ${SERVICE_KEY}`,
      "content-type": "application/json",
      prefer: "resolution=merge-duplicates,return=minimal"
    },
    body: JSON.stringify(rows),
    signal: AbortSignal.timeout(20000)
  });
  if (!res.ok) {
    throw new Error(`${table}: HTTP ${res.status} ${await res.text()}`);
  }
  console.log(`  ✓ ${table}: ${rows.length} dòng`);
}

function slotTime(manifest, slot) {
  const ms = Number(manifest.genesis_time_ms || 0) + Number(slot || 0) * Number(manifest.slot_ms || 0);
  return new Date(ms || Date.now()).toISOString();
}

const manifest = JSON.parse(fs.readFileSync(MANIFEST_PATH, "utf8"));
const poolAddress = manifest.pool.address;
const now = new Date().toISOString();

/* 1. Đọc trạng thái mạng từ SolBank RPC */
let health = "ok";
let stats, version, genesisHash, nodes;
try {
  health = await rpc("getHealth");
  stats = await rpc("getStats");
  version = await rpc("getVersion");
  genesisHash = await rpc("getGenesisHash");
  nodes = await rpc("getClusterNodes");
} catch (err) {
  console.error("Không gọi được RPC SolBank:", err.message);
  try {
    await upsert("nuddle_solbank_network", [{ id: 1, healthy: false, synced_at: now }], "id");
  } catch (writeErr) {
    console.error("Không cập nhật được trạng thái mạng:", writeErr.message);
  }
  process.exit(1);
}

const finalized = [{ commitment: "finalized" }];

/* 2. Đọc quỹ, từng ví và từng tài khoản khách hàng */
const pool = await rpc("getPool", [poolAddress, ...finalized]);

const balances = new Map();
for (const wallet of manifest.wallets) {
  try {
    balances.set(wallet.address, await rpc("getBalance", [wallet.address, ...finalized]));
  } catch (err) {
    console.warn(`  ! getBalance ${wallet.label}: ${err.message}`);
    balances.set(wallet.address, 0);
  }
}

const customers = [];
for (const account of manifest.accounts) {
  const wallet = manifest.wallets.find((w) => w.address === account.wallet);
  if (!wallet) continue;
  try {
    const data = await rpc("getCustomer", [poolAddress, wallet.address, ...finalized]);
    customers.push({ wallet, data });
  } catch (err) {
    console.warn(`  ! getCustomer ${wallet.label}: ${err.message}`);
  }
}

/* 3. Cập nhật trạng thái từng giao dịch đã có trong manifest */
const txRows = [];
for (const entry of manifest.ledger) {
  let status = entry.status || "finalized";
  let slot = entry.slot || 0;
  let errorText = entry.error || null;
  try {
    const st = await rpc("getSignatureStatus", [entry.signature]);
    if (st) {
      if (st.slot != null) slot = st.slot;
      if (st.err) {
        status = "failed";
        errorText = typeof st.err === "string" ? st.err : JSON.stringify(st.err);
      } else {
        status = st.confirmationStatus === "finalized" ? "finalized" : "pending";
      }
    }
  } catch (err) {
    console.warn(`  ! getSignatureStatus: ${err.message}`);
  }
  txRows.push({
    signature: entry.signature,
    action: entry.action,
    wallet_address: entry.wallet || null,
    pool_address: entry.pool || null,
    account_address: entry.account || null,
    amount_lamports: entry.amount_lamports ?? null,
    slot,
    status,
    error: errorText,
    created_at: slotTime(manifest, slot)
  });
}

/* 4. Ghi vào Supabase (service_role, bỏ qua RLS) — thứ tự theo khóa ngoại */
console.log(`Đồng bộ SolBank (${RPC_URL}) → ${SUPABASE_URL}`);

await upsert(
  "nuddle_solbank_wallets",
  manifest.wallets.map((w) => ({
    wallet_address: w.address,
    user_id: w.user_id || null,
    label: w.label,
    role: w.role,
    lamports: balances.get(w.address) || 0,
    synced_at: now
  })),
  "wallet_address"
);

await upsert(
  "nuddle_solbank_pools",
  [{
    address: pool.address,
    name: pool.name,
    admin_wallet: pool.admin,
    liquidity_lamports: pool.liquidity,
    total_borrows_lamports: pool.total_borrows,
    total_value_lamports: pool.total_value,
    total_shares: pool.total_shares,
    total_collateral_lamports: pool.total_collateral,
    borrow_rate_bps: pool.borrow_rate_bps,
    period_slots: pool.period_slots,
    collateral_ratio_bps: pool.collateral_ratio_bps,
    liquidation_bonus_bps: pool.liquidation_bonus_bps,
    borrow_index: pool.borrow_index,
    utilization: pool.utilization,
    share_price: pool.share_price,
    synced_at: now
  }],
  "address"
);

await upsert(
  "nuddle_solbank_accounts",
  customers.map(({ wallet, data }) => ({
    address: data.address,
    pool_address: data.pool,
    owner_wallet: wallet.address,
    shares: data.shares,
    deposit_value_lamports: data.deposit_value,
    collateral_lamports: data.collateral,
    debt_lamports: data.debt,
    available_to_borrow_lamports: data.available_to_borrow,
    healthy: data.healthy,
    synced_at: now
  })),
  "address"
);

await upsert("nuddle_solbank_tx", txRows, "signature");

await upsert(
  "nuddle_solbank_nodes",
  (nodes || []).map((n) => ({
    identity: n.identity,
    stake: n.stake,
    gossip: n.gossip,
    rpc: n.rpc,
    last_vote_slot: n.last_vote_slot ?? null,
    synced_at: now
  })),
  "identity"
);

await upsert(
  "nuddle_solbank_network",
  [{
    id: 1,
    healthy: health === "ok",
    version: version["solbank-core"] || null,
    sha256_backend: version["sha256-backend"] || null,
    genesis_hash: genesisHash,
    head_slot: stats.head_slot,
    finalized_slot: stats.finalized_slot,
    clock_slot: stats.clock_slot,
    transaction_count: stats.transaction_count,
    validator_count: (nodes || []).length,
    genesis_time_ms: manifest.genesis_time_ms,
    slot_ms: manifest.slot_ms,
    synced_at: now
  }],
  "id"
);

console.log(`Xong. Slot đã chốt: ${stats.finalized_slot}, giao dịch trên chuỗi: ${stats.transaction_count}, quỹ ${pool.name}: ${Number(pool.total_value) / 1e9} SOL.`);
