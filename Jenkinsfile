// Jenkinsfile — ShopOps Automated CI/CD Pipeline
// Stages: Build Docker Image -> Trivy Security Scan -> Push to Registry (ECR or VPC Registry) -> Deploy to Kubernetes

pipeline {
    agent any

    environment {
        AWS_REGION  = 'us-east-1'
        CLUSTER     = 'eks-shopops'
        ECR_REPO    = 'retail-ui'
        KUBECONFIG  = '/var/lib/jenkins/.kube/config'
    }

    stages {
        stage('Resolve Target Environment') {
            steps {
                script {
                    env.AWS_ACCOUNT = sh(
                        script: 'aws sts get-caller-identity --query Account --output text',
                        returnStdout: true
                    ).trim()

                    def ecrExists = sh(
                        script: "aws ecr describe-repositories --repository-names ${env.ECR_REPO} --region ${env.AWS_REGION} >/dev/null 2>&1",
                        returnStatus: true
                    ) == 0

                    if (ecrExists) {
                        env.DEPLOY_MODE = 'eks'
                        env.IMAGE_REPO  = "${env.AWS_ACCOUNT}.dkr.ecr.${env.AWS_REGION}.amazonaws.com/${env.ECR_REPO}"
                    } else {
                        env.DEPLOY_MODE = 'sandbox'
                        def registryFile = '/var/lib/jenkins/.kube/sandbox_registry'
                        if (fileExists(registryFile)) {
                            env.IMAGE_REPO = readFile(registryFile).trim() + '/retail-ui'
                        } else {
                            error('Neither ECR repository nor sandbox registry configuration found.')
                        }
                    }
                    env.IMAGE_TAG = "${env.IMAGE_REPO}:${env.BUILD_NUMBER}"
                    echo "Resolved mode=${env.DEPLOY_MODE}, target image=${env.IMAGE_TAG}"
                }
            }
        }

        stage('Build Docker Image') {
            steps {
                sh "docker build -t ${IMAGE_TAG} src/ui"
            }
        }

        stage('Trivy Security Scan') {
            steps {
                sh "TMPDIR=/var/lib/jenkins/tmp trivy image --cache-dir /var/lib/jenkins/.cache/trivy --severity HIGH,CRITICAL --exit-code 0 ${IMAGE_TAG}"
            }
        }

        stage('Push Container Image') {
            steps {
                script {
                    if (env.DEPLOY_MODE == 'eks') {
                        sh """
                            aws ecr get-login-password --region ${AWS_REGION} | docker login --username AWS --password-stdin ${AWS_ACCOUNT}.dkr.ecr.${AWS_REGION}.amazonaws.com
                            docker push ${IMAGE_TAG}
                        """
                    } else {
                        sh "docker push ${IMAGE_TAG}"
                    }
                }
            }
        }

        stage('Deploy to Kubernetes') {
            steps {
                script {
                    if (env.DEPLOY_MODE == 'eks') {
                        sh "aws eks update-kubeconfig --name ${CLUSTER} --region ${AWS_REGION}"
                    }
                    sh """
                        kubectl set image deployment/ui ui=${IMAGE_TAG} -n retail
                        kubectl rollout status deployment/ui -n retail --timeout=180s
                        kubectl get pods -n retail -l app.kubernetes.io/name=ui
                    """
                }
            }
        }
    }

    post {
        always {
            cleanWs()
        }
    }
}
