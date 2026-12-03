import { CloudWatchClient, PutMetricDataCommand } from "@aws-sdk/client-cloudwatch";

import { createHandler } from "./collector.mjs";

const cloudWatch = new CloudWatchClient({ region: process.env.AWS_REGION });

export const handler = createHandler((input) => (
  cloudWatch.send(new PutMetricDataCommand(input))
));
