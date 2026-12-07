import { createHealthRouteHandler } from '@digitalcanopy/health';

export const GET = createHealthRouteHandler({
  appId: 'war-second-wind',
  displayName: 'War: Second Wind',
  version: '1.0.0+1',
});
