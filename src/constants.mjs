/** 这套接管依赖的千问主机名（与第三方源码 src/constants.mjs 保持一致）。 */
export const SIRI_HOST = "prod-yabuli.qianwen.com";
export const OAUTH_HOST = "oauth2-open.qianwen.com";
export const IMAGE_HOST = "yabuli-sh-prod.oss-cn-shanghai.aliyuncs.com";
export const MANAGED_HOSTNAMES = [SIRI_HOST, OAUTH_HOST, IMAGE_HOST];

export const IMAGE_LOCAL_PREFIX = "/yabuli/image-generation/prod/final/siri-llm/";
export const IMAGE_LOCAL_PATTERN = /^\/yabuli\/image-generation\/prod\/final\/siri-llm\/[0-9a-f]+\.(?:png|jpg|webp)(?:\?.*)?$/;
export const SIRI_REQUEST_PATTERN = /^\/v1\/sessions\/(?:[\w-]+\/)?responses(?:\?.*)?$/;
export const ACCOUNT_PATH = "/gateway/oauth2/me";
export const ENTRY_PATH = "/gateway/oauth/banned";
export const PANEL_PATH = "/siri-llm/";

export const DAEMON_LABEL = "com.neartop.siriaiultra";
export const PRODUCT_NAME = "SiriAIUltra";
