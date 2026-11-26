export const AEVUM_TESTNET = {
  chainId: 44005,
  chainIdHex: '0xabe5',
  name: 'QDay Aevum Testnet',
  rpcUrl: 'https://rpc-test.qday.info',
  explorer: 'https://explorer-test.qday.info',
  faucetUrl: 'https://faucet.qday.info',
  tusd8: {
    address: '0x456569838f1d43009A91ebA4263147Afd7233483',
    implementation: '0xd6be708f41b07b2f4a7b48889b8e16626e317597',
    name: 'tUSD8',
    symbol: 'tUSD8',
    version: '2',
    decimals: 6,
    domainSeparator: '0x7838e6c46f8f9874236c9747d9896552a03d22c7c3e701b198879de2cb658022',
  },
  routerDeployment: {
    status: 'DEPLOYED_LIVE' as 'PENDING_TESTNET_FAUCET' | 'DEPLOYED_LIVE',
    deployer: '0xEcA8Ac4BE10da6977f19Dc7D85Bb5951914B97B5',
    routerAddress: '0xF7Cbd0ca6c7A7360C9792fE3CE94656a4A01070B',
    deployTxHash: '0x13f27fbf4d2a076dec010fe4fbcb45a81c36098fd6d394301f40d7f0623d5a7b',
    deployBlock: 4171879,
    domainSeparator: '0x5e3dabfcd4724b6e255cdae5485aadbdfd8f65bb478524900b385327f1436a65',
  },
} as const;

export interface AevumLiveTelemetry {
  blockNumber: number | null;
  tusd8TotalSupply: number | null;
  tusd8Version: string | null;
  tusd8DomainSeparator: string | null;
  isLive: boolean;
  syncedAt: number;
}

async function rpcCall(method: string, params: unknown[]): Promise<string | null> {
  const ctrl = new AbortController();
  const timer = window.setTimeout(() => ctrl.abort(), 5500);
  try {
    const res = await fetch(AEVUM_TESTNET.rpcUrl, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ jsonrpc: '2.0', id: 1, method, params }),
      signal: ctrl.signal,
    });
    if (!res.ok) return null;
    const json = (await res.json()) as { result?: string };
    return json.result ?? null;
  } catch {
    return null;
  } finally {
    window.clearTimeout(timer);
  }
}

function decodeAbiString(hex: string | null): string | null {
  if (!hex || hex.length < 130) return null;
  try {
    const clean = hex.slice(2);
    const len = parseInt(clean.slice(64, 128), 16);
    const bytesHex = clean.slice(128, 128 + len * 2);
    let out = '';
    for (let i = 0; i < bytesHex.length; i += 2) {
      out += String.fromCharCode(parseInt(bytesHex.slice(i, i + 2), 16));
    }
    return out;
  } catch {
    return null;
  }
}

export async function fetchAevumTelemetry(): Promise<AevumLiveTelemetry> {
  const tusd8 = AEVUM_TESTNET.tusd8.address;
  const [blockHex, supplyHex, versionHex, domainHex] = await Promise.all([
    rpcCall('eth_blockNumber', []),
    rpcCall('eth_call', [{ to: tusd8, data: '0x18160ddd' }, 'latest']),
    rpcCall('eth_call', [{ to: tusd8, data: '0x54fd4d50' }, 'latest']),
    rpcCall('eth_call', [{ to: tusd8, data: '0x3644e515' }, 'latest']),
  ]);

  const blockNumber = blockHex ? parseInt(blockHex, 16) : null;
  const tusd8TotalSupply = supplyHex ? Number(BigInt(supplyHex)) / 1e6 : null;
  const tusd8Version = decodeAbiString(versionHex);
  const tusd8DomainSeparator = domainHex && domainHex.length === 66 ? domainHex : null;

  return {
    blockNumber,
    tusd8TotalSupply,
    tusd8Version,
    tusd8DomainSeparator,
    isLive: blockNumber !== null && tusd8TotalSupply !== null,
    syncedAt: Date.now(),
  };
}
