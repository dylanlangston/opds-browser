export interface NetResult {
  status: number;
  body: Uint8Array;
  headers: Record<string, string>;
}

export class BrowserNetwork {
  async respond(
    url: string,
    method: string,
    headers: Record<string, string>,
    body: Uint8Array | null
  ): Promise<NetResult> {
    const requestHeaders: Record<string, string> = {};
    for (const [key, value] of Object.entries(headers)) {
      if (key.toLowerCase() !== 'accept') {
        requestHeaders[key] = value;
      }
    }
    let response: Response;
    try {
      response = await fetch(url, {
        method,
        headers: requestHeaders,
        body: method === 'GET' || method === 'HEAD' ? undefined : (body as BodyInit | null),
        redirect: 'follow',
      });
    } catch (error) {
      const reason = error instanceof Error ? error.message : String(error);
      throw new Error(`network error (${reason}); the catalog server must allow CORS`);
    }
    const outHeaders: Record<string, string> = {};
    response.headers.forEach((value, key) => {
      outHeaders[key] = value;
    });
    return {
      status: response.status,
      body: new Uint8Array(await response.arrayBuffer()),
      headers: outHeaders,
    };
  }
}
